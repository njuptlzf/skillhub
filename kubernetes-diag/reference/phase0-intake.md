## Phase 0: Intake and Collection Plan

### Step 0.1: Mode and access gate

Ask the user to choose the working mode:

```text
A. [Diagnosis - Live] At least one live channel: a shell on target nodes, and/or a working kubeconfig. With kubeconfig only, the API plane is live and the host plane is customer-assisted (Step 0.1b).
B. [Diagnosis - Offline] No live channel. Generate a one-shot script bundle for the customer to run, then analyze returned diagnostic bundles.
C. [Inspection] No active failure. Perform a proactive health inspection (巡检) of the cluster.
```

Default to **B** when unclear. Do not assume customer environment access.

For mode C, skip Step 0.2/0.3 symptom intake and go directly to Step 0.4 collector selection with full module set. After collection, enter Phase I (Inspection) instead of Phase 1.

### Step 0.1b: Evidence access — API plane vs host plane

Two independent questions decide what can be collected. Do not collapse them into "local vs remote".

1. **API plane** — is a working kubeconfig available (directly, via proxy, or from a jump host)? If yes, the API is a **live** channel: objects, events, logs, pod views and the kubelet `/logs/` endpoint are queryable now, and follow-up queries are interactive. See `reference/kubeconfig-access.md`.
2. **Host plane** — can a shell run on the nodes? Either the agent executes there, or the customer runs the collector on each node and returns the bundle.

| Posture | API | Host | Live evidence | Gaps to state |
|---|---|---|---|---|
| Full live | yes | agent shell on nodes | API + full host collectors; host follow-up is interactive | only RBAC |
| API live, host assisted | yes | customer runs the collector bundle | API plane live now; host plane arrives as a returned snapshot | host cron/journald/systemd invisible until the bundle returns; no interactive host follow-up |
| Host live, no API | no | agent shell on a node | that node's host plane | multi-node host facts and all API objects are gaps |
| Offline | no | customer runs the bundle | nothing until the bundle returns | every conclusion is a snapshot |

Rules:

- **A kubeconfig is not "remote".** It is a live API channel — call it *API-live*. Offline means no live channel at all; the analysis then runs on returned bundles only.
- **A kubeconfig does not reach the host plane.** Multi-node journald, systemd, `crictl`, `containerd config dump`, host filesystem and `/proc` still need a shell on each node — the agent's (full live) or the customer's (assisted). Ask for the host bundle together with the API questions, not after the first hypothesis fails.
- **Assisted host collection reuses the mode-B bundle.** Do not invent a second script: hand over the same one-shot bundle, then merge the returned host plane with the live API evidence.
- **API-only scripts emit only API-reachable commands.** Host-shell commands (systemctl, journalctl, host `df`, `uname`) never belong in an API-only script; take node facts from `kubectl get nodes -o json` and per-pod views from `kubectl exec`.
- **Blind planes are evidence gaps, not health signals.** State which plane is missing in the report; never read absence as healthy.

### Step 0.2: Baseline facts

Baseline questions, all optional — the agent auto-collects and verifies these facts from the cluster regardless of the answers: node count and roles, problem nodes, deployment type, runtime, operations right before onset, onset vs first-detection times. The onset→detection gap sets the collection window (`journalctl --since`, event backtracking depth).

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

### Step 0.3b: Zero-info topology discovery (principle, not a checklist)

When the customer can provide no topology information, enumerate the observable planes BEFORE forming any architecture hypothesis:

1. **API plane** — CRDs + instances, CronJobs, events, ownerReferences chains. Covers ONLY components that transit the Kubernetes API. Absence here proves nothing.
2. **Node plane** (local access only) — `systemctl list-timers`, `/etc/cron*`, `crictl ps`, `journalctl`. Host-level triggers (e.g. a mysqldump/etcdctl/rsync job, an external backup agent) are completely invisible to the API plane.
3. **Prior plane** — ask once whether a postmortem / replay document of a similar failure exists (another customer, internal wiki, previous incident). Treat it as priors for targeted collection, never as confirmed topology.

Rules:

- This is a menu of observation surfaces, not a model. Extend it from evidence.
- Never encode a specific trigger chain (e.g. "backup = CR → operator → client → object store") into analysis steps. Real chains may mix pod and non-pod components, use non-S3 destinations, or be triggered entirely off-API. Hypothesize the chain per case and verify each hop with a locator.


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
- Trace the request path the user describes. Typical layers (for example only, not a checklist): User → Frontend → Backend → cache / database / message queue / coordination service.
- User answers are clues, not confirmed facts. Verify by checking the component's logs or state.

**3. Follow the actual dependency chain, not a fixed component order:**
When all Pods and Services look healthy but a business operation fails, verify controller readiness, then trace the failing request through the components that this deployment actually uses. Do not assume a standard middleware list or a priority order — the dependency graph differs per system. `examples/redis-silent-failure.md` is one case (a cache silently returning empty data) that illustrates the method, not a default sequence.

**4. Generate targeted verification commands:**
When existing logs are insufficient, generate read-only diagnostic commands specific to the inferred component and ask the user to run them. Commands must be tailored to the actual configuration and suspected failure mode, not generic templates.

For a real-world case where this approach identified Redis as root cause, see [examples/redis-silent-failure.md](examples/redis-silent-failure.md).
