## Phase 0: Intake and Collection Plan

### Step 0.1: Mode and access gate

Ask the user to choose the working mode:

```text
A. [Diagnosis - Live] Agent is inside the customer environment and can directly execute commands on target nodes.
B. [Diagnosis - Offline] Agent is not inside the customer environment. Generate a one-shot script bundle for the customer to run, then analyze returned diagnostic bundles.
C. [Inspection] No active failure. Perform a proactive health inspection (巡检) of the cluster.
```

Default to **B** when unclear. Do not assume customer environment access.

For mode C, skip Step 0.2/0.3 symptom intake and go directly to Step 0.4 collector selection with full module set. After collection, enter Phase I (Inspection) instead of Phase 1.

### Step 0.2: Baseline facts

Use [intake-questions.md](reference/intake-questions.md).

Rules:

- Only ask objective background and recent operations.
- Never ask the user to classify the main symptom or identify root cause.
- Never include project-specific components in the baseline checklist.
- User answers are hints, not evidence. Always verify against collected bundles.
- **All baseline questions are optional.** If the user answers "unknown" or leaves an item blank, the agent must not mechanically re-ask the same question. Treat every user answer as a *hypothesis to verify* against collected bundles, never as confirmed evidence.
- **Clue-driven follow-up is allowed.** The agent may re-engage the user only when a *concrete clue* surfaces during diagnosis (for example, kubelet restarted three times at 23:00 → "did anything happen around 23:00 last night?"). Empty follow-up is forbidden.
- **Agent must actively reconstruct operation history** from observable signals when the user does not know: `journalctl` for service restart timelines, `kubectl get events` for cluster events, `/var/log/audit/audit.log` for syscalls, file mtimes under `/etc/kubernetes` and `/etc/containerd` for config drift, etcd revision growth rate for write activity. Do not passively wait for the user to volunteer it.
- **Mode B caveat.** Step 0.1 already resolved the access model and the script-host decision. This checklist assumes the mode is settled. Do not re-ask the access question ("Can the agent run commands on customer nodes?") here.

After the checklist, always ask: "Is there anything else you think is relevant?"

### Step 0.3: Open supplement

The user may provide unstructured information, screenshots, error messages, or known restrictions.

Rules:

- Treat all user-supplemented information as clues only.
- Do not use user descriptions as root cause without bundle verification.
- Allow the user to describe what they observed; do not require correct Kubernetes terminology.

### Step 0.4: Collector selection

Use [collector-selection.md](reference/collector-selection.md) to translate deployment type, runtime, symptoms, and user hints into collector modules.

Default policy: when runtime or deployment type is `unknown`, run more collectors, not fewer. Read-only collection is cheap compared to a second customer round-trip.

### Step 0.5: Normalize diagnostic bundle

All collectors write into the same output hierarchy. Both live-mode and offline-mode bundles must converge to:

```text
node-diag-<hostname>-<timestamp>/
```

Continue to Phase 1 only after bundles from all relevant nodes are normalized.

### Step 0.6: Business call chain and component dependency analysis

When a business-level symptom is reported (login failure, API returning null, page timeout), before entering node-level diagnosis, reconstruct the business call chain to identify which component is actually failing.

**1. Trace the request boundary:**
- Ask the user: "Can you find the failing request in both the frontend/ingress log and the backend log?"
- The user may use any correlation mechanism available to their system: request ID in headers, timestamp matching, source IP, URL keyword search, or their own distributed tracing system.
- If the request appears in the frontend log but NOT in the backend log: the request was likely intercepted or dropped by middleware before reaching the application. Shift focus to middleware components.
- If the request appears in both: the failure is inside the application logic, not the network path.

**2. Infer component dependencies from the failing request:**
- For each failing request, ask the user: "What data does this endpoint read or write?"
- Trace the likely request path: User → Frontend → Backend → (Cache / Database / Message Queue / Coordination Service).
- User answers are clues, not confirmed facts. Verify by checking the component's logs or state.

**3. Middleware-first principle:**
When all Pods are Running and healthy but a business operation fails, the problem is overwhelmingly likely in a middleware component. Check in priority order: cache (Redis, Memcached) → database → message queue → coordination service (ZK, etcd) → only then node/kubelet/CNI.

**4. Generate targeted verification commands:**
When existing logs are insufficient, generate read-only diagnostic commands specific to the inferred component and ask the user to run them. Commands must be tailored to the actual configuration and suspected failure mode, not generic templates.

For detailed methodology, see [reference/business-call-chain.md](reference/business-call-chain.md).
For a real-world case where this approach identified Redis as root cause, see [examples/redis-silent-failure.md](examples/redis-silent-failure.md).

