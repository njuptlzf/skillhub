---
name: kubernetes-diag
description: Diagnose Kubernetes node and control-plane failures, and perform proactive cluster health inspections. Analyzes kubelet, containerd, crictl, CNI, flannel, kube-proxy, etcd, OS resources, time sync, and network data. Use when investigating K8s NodeNotReady, SandboxChanged, CrashLoopBackOff, container runtime drift, cgroup driver mismatch, Service ClusterIP failures, multi-master control-plane recovery issues, or when performing cluster health inspection, patrol, 巡检, post-deploy verification, or periodic health check.
---

# Kubernetes Diagnostic Workflow — thin resolver

Diagnose by collecting consistent node bundles, comparing nodes horizontally, then tracing one node vertically through kubelet → runtime → CNI → control-plane → OS. This file is a **router**; detailed procedures live in `reference/`.

## Step 0 — mode gate (always first)

Ask the user to choose:

- **A (Diagnosis - Live)**: agent can execute read-only commands on target nodes.
- **B (Diagnosis - Offline)**: generate a one-shot bundle for the customer; analyze returned bundles.
- **C (Inspection)**: no active failure; proactive health inspection (巡检).

Default to **B** when unclear. Mode C skips symptom intake and enters `reference/inspection-mode.md` after collection.

## Hard rules

- User answers are **hints**, not evidence. Verify against collected bundles; never ask the user to classify the root cause.
- Collection is **read-only**. Do not mutate customer systems during diagnosis.
- Compare failing nodes with healthy peers **before** deep-diving one node.
- Use `crictl info` / `containerd config dump` for effective runtime values, not raw config grep.
- Pod status ≠ service status: validate controller `spec.replicas` vs `status.readyReplicas` before accepting a reported Pod as evidence.
- Middleware-first for business failures: when all Pods are Running but a business operation fails, trace the call chain and check Redis → DB → MQ → ZK before infrastructure.
- Inspection mode produces a health report, not a root-cause analysis.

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

**Fast path**: when a kubeconfig exists, start with the kubelet `/logs/` channel (`reference/node-log-channel.md`) — it is read-only, covers all nodes, and needs no host shell. If one horizontal sweep plus one diff establishes a concrete cause with a locator and the fix is local/low-blast-radius, go to Phase 7 without forcing Phases 3–6. Do not take the fast path for multi-node, cross-service, wide-blast-radius, or mode C cases.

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

## Completion criteria

- Mode chosen and stated.
- Evidence table built from normalized bundles / `/logs/` sweep.
- Peer comparison and symptom validation recorded.
- Hypothesis or health score is evidence-backed with locators.
- Report includes fix or recommended actions; postmortem includes prevention measures where applicable.
