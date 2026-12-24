---
name: kubernetes-diag
version: 1.0.0
display_name: Kubernetes 诊断
display_name_en: Kubernetes Diagnostic
description: Diagnose Kubernetes node and control-plane failures, and perform proactive cluster health inspections. Analyzes kubelet, containerd, crictl, CNI, flannel, kube-proxy, etcd, OS resources, time sync, and network data. Use when investigating K8s NodeNotReady, SandboxChanged, CrashLoopBackOff, container runtime drift, cgroup driver mismatch, Service ClusterIP failures, multi-master control-plane recovery issues, or when performing cluster health inspection, patrol, 巡检, post-deploy verification, or periodic health check.
description_zh: 诊断 Kubernetes 节点与控制面故障，并在巡检场景下输出健康报告。覆盖 kubelet、containerd、CRI、CNI、kube-proxy、etcd、系统资源与时间同步等证据链，适用于 NodeNotReady、SandboxChanged、CrashLoopBackOff、运行时漂移、Service ClusterIP 异常和多主控制面恢复。
description_en: Diagnose Kubernetes node and control-plane failures and run proactive health inspections. Covers kubelet, containerd, CRI, CNI, kube-proxy, etcd, OS resources and time-sync evidence for NodeNotReady, SandboxChanged, CrashLoopBackOff, runtime drift, Service ClusterIP failures, and multi-master control-plane recovery.
---

# Kubernetes Diagnostic Workflow — thin resolver

Diagnose by collecting consistent node bundles, comparing nodes horizontally, then tracing one node vertically through kubelet → runtime → CNI → control-plane → OS. This file is a **router**; detailed procedures live in `reference/`.

## Step 0 — mode gate (always first)

Ask the user to choose:

- **A (Diagnosis - Live)**: agent can execute read-only commands on target nodes.
- **B (Diagnosis - Offline)**: generate a one-shot bundle for the customer; analyze returned bundles.
- **C (Inspection)**: no active failure; proactive health inspection (巡检).

Default to **B** when unclear. Mode C skips symptom intake and enters `reference/inspection-mode.md` after collection.

## First move when a kubeconfig exists

Pull node logs through the kubelet `/logs/` endpoint **before** asking for SSH, offline bundles, or screenshots. It is read-only, covers every node the same way, and needs no shell on the host. Load `reference/node-log-channel.md` for commands and limits. Empty `dmesg` is not "no kernel errors"; `journal/` is binary and needs a host shell.

## Hard rules

- User answers are **hints**, not evidence. Verify against collected bundles; never ask the user to classify the root cause.
- Collection is **read-only**. Do not mutate customer systems during diagnosis.
- Compare failing nodes with healthy peers **before** deep-diving one node.
- Use `crictl info` / `containerd config dump` for effective runtime values, not raw config grep.
- Pod status ≠ service status: validate controller `spec.replicas` vs `status.readyReplicas` before accepting a reported Pod as evidence.
- Middleware-first for business failures: when all Pods are Running but a business operation fails, trace the call chain and check Redis → DB → MQ → ZK before infrastructure.
- Inspection mode produces a health report, not a root-cause analysis.
- `RuntimeReady=true` is liveness only, not configuration correctness. `SandboxChanged` is a symptom requiring upstream analysis.
- Stale Pods (`ContainerStatusUnknown` / `Evicted`, high AGE after a node restart) are GC lag, not active failures; classify and dismiss them explicitly.
- Separate generic Kubernetes facts from installer-specific behavior.
- Collectors follow the **three-layer rule** (`reference/collector-selection.md`): built in = primitives + fact discoverers (`scripts/lib/diag-lib.sh`, baseline modules); never built in = environment-specific *answers* (ports, paths, layouts, product/customer logic). Capture fully or derive from processes — never whitelists. Kubernetes has many installation methods; a module that assumes one is an optional increment, not the baseline.
- If fixed collectors cannot answer the current question, generate a targeted read-only script on the spot: source `scripts/lib/diag-lib.sh` for primitives/discoverers, write only the problem-specific logic, output under `$OUTDIR/dynamic/`, and execute it once before delivery. Details: `reference/important-rules.md` §16.
- Analysis hints ("What to look for" / "Typical signs" lists) and `*-grep` files are **non-exhaustive navigation aids**, never whitelists or negative evidence. Read and search the full captures (`01-kubelet.log`, `03-containerd.log`, `11-dmesg.txt`, `journal.log`); absence of error lines never proves health. Details: `reference/important-rules.md` §20.

## Phase skeleton (diagnosis A/B)

0. Intake + collector selection + normalize bundles → `reference/phase0-intake.md`
1. Inventory, symptom validation, timeline → `reference/symptom-validation.md`
2. Horizontal runtime diff (kubelet cgroupDriver, effective SystemdCgroup, containerd/runc versions, cgroup fs, CRI endpoint, CNI paths)
3. Kubelet / containerd restart chain
4. CNI, Service network, control-plane entrypoint
5. OS resources, kernel, time, external triggers
6. Ranked root-cause hypothesis matrix
7. Fix recommendation by blast radius
8. Postmortem (timeline, evidence, layered root cause, missed signals, fix, **prevention measures**) → `reference/postmortem-template.md`

**Fast path**: after the `/logs/` sweep, if one horizontal diff establishes a concrete cause with a locator and the fix is local/low-blast-radius, go to Phase 7 without forcing Phases 3–6. Do not take the fast path for multi-node, cross-service, wide-blast-radius, or mode C cases — the log sweep still applies, but the analysis goes through the normal phases.

## Deep-load routing — only on trigger

| Trigger | Load |
|---|---|
| Mode A/B intake, baseline questions, collector selection, business call chain | `reference/phase0-intake.md` |
| kubeconfig available / node syslog, kern.log, dmesg, restart timeline | `reference/node-log-channel.md` |
| User reports an abnormal Pod or service | `reference/symptom-validation.md` |
| Phase 2–7 detail, hypothesis matrix, postmortem structure | `reference/analysis-phases.md` |
| Mode C inspection | `reference/inspection-mode.md` |
| Full rule list before finalizing a report | `reference/important-rules.md` |
| Other per-topic knowledge | `reference/intake-questions.md`, `collector-selection.md`, `component-specific-checks.md`, `diagnostic-file-map.md`, `business-call-chain.md`, `industry-baseline.md`, `inspection-baseline.md`, `inspection-report-template.md`, `examples/redis-silent-failure.md` |
| Maintaining / trimming this skill (evaluation, deleting phase docs) | `reference/skill-evaluation.md` |

> **Freeze**: the phase/step documents (`phase0-intake.md`, `analysis-phases.md`, `analysis-playbook.md`, `symptom-validation.md`, `business-call-chain.md`, `postmortem-template.md`) and `intake-questions.md` are **frozen** until a decision rule in `reference/skill-evaluation.md` fires. Do not delete or rewrite them based on impression.

## Completion criteria

- Mode chosen and stated.
- Evidence table built from normalized bundles / `/logs/` sweep.
- Peer comparison and symptom validation recorded.
- Hypothesis or health score is evidence-backed with locators.
- Report includes fix or recommended actions; postmortem includes prevention measures.
