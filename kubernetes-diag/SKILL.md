---
name: kubernetes-diag
version: 2.3.3
display_name: Kubernetes 诊断与服务排查
display_name_en: Kubernetes Infrastructure and Service Diagnostics
description: Diagnose Kubernetes infrastructure and the services running on it, not only nodes. Two evidence paths. (1) Node and control plane — kubelet, containerd/CRI, CNI, kube-proxy, etcd, OS resources, kernel, time sync, multi-master recovery. (2) Service and business chain — when Pods and Services look healthy but requests fail, validate controller readiness, then trace the failing request along the actual dependency chain of that system; components and their order vary by deployment, and silent failures (successful responses with missing data) are one class to check. Collects read-only node bundles or analyzes offline bundles, and runs proactive health inspections. Use for NodeNotReady, SandboxChanged, CrashLoopBackOff, runtime or cgroup-driver drift, Service ClusterIP failures, node restart chains, login or API failures, 502/504, timeouts, service dependency errors, cluster inspection, patrol, 巡检, post-deploy verification, periodic health check, and postmortems.
description_zh: 端到端诊断 Kubernetes 环境与其上运行的服务，而不只是节点故障。两条证据链。(1) 节点与控制面——kubelet、containerd/CRI、CNI、kube-proxy、etcd、系统资源、内核、时间同步、多主控制面恢复。(2) 服务与业务调用链——Pod 与 Service 看似正常但请求失败时，先校验控制器 readyReplicas，再沿该系统的真实依赖链追踪；组件与顺序因部署而异，响应成功但数据缺失的静默故障只是需要排查的一类。支持只读采集节点包或分析离线包，并做主动巡检输出健康报告。适用于 NodeNotReady、SandboxChanged、CrashLoopBackOff、运行时或 cgroup driver 漂移、Service ClusterIP 异常、节点重启链、登录/接口失败、502/504、超时、服务依赖异常、集群巡检、巡检、部署后验证、周期健康检查与故障复盘。
description_en: Diagnose Kubernetes infrastructure and its services end to end, not just node failures. Two evidence paths. (1) Node and control plane — kubelet, containerd/CRI, CNI, kube-proxy, etcd, OS resources, kernel, time sync, multi-master recovery. (2) Service and business chain — when Pods and Services look healthy but requests fail, verify controller readiness, then trace the failing request along the actual dependency chain of that system; components and their order vary by deployment, and silent failures (successful responses with missing data) are one class to check. Collects read-only node bundles or analyzes offline bundles, and runs proactive health inspections. Use for NodeNotReady, SandboxChanged, CrashLoopBackOff, runtime or cgroup-driver drift, Service ClusterIP failures, node restart chains, login or API failures, 502/504, timeouts, service dependency errors, cluster inspection, patrol, 巡检, post-deploy verification, periodic health checks, and postmortems.
---

# Kubernetes Diagnostic Workflow — thin resolver

Diagnose by matching the question to the cheapest evidence that can answer it. When the host plane is involved, collect consistent node bundles, compare nodes horizontally, then trace one node vertically through kubelet → runtime → CNI → control-plane → OS. This file is a **router**; detailed procedures live in `reference/`.

## Question triage — before the mode gate

Classify the question first. The class decides which evidence can answer it; the mode gate only decides the channel for that evidence. Heavy collection is not a default.

| Question class | Answering evidence | Do not collect for it |
|---|---|---|
| Configuration provenance / expected state ("where is X configured", "what will be installed") | the artifact that defines the value: chart values, CR/StatefulSet env, ConfigMap/Secret, installer parameters, platform DB | node bundles, journald, runtime diff |
| Runtime failure on nodes (NodeNotReady, restarts, OOM, disk, cgroup, CNI) | host plane: bundles, journald, crictl, kernel logs | platform DB, chart values |
| Business request failure with healthy Pods | API objects, controller readiness, dependency chain, request logs | multi-node host bundles unless one hop needs them |
| Capacity / no active failure | inspection modules | failure-phase deep dives |

**Only collect what can change the answer.** If a plane cannot discriminate between the live hypotheses, do not collect it; if the answer needs it but it is unreachable, record that as a gap. Ascend one rung at a time:

1. Defining artifact — values, CR, ConfigMap/Secret, installer parameters, source repo, platform DB.
2. API objects — describe, events, controller status.
3. Pod logs / `kubectl exec` read-only.
4. Single-node host bundle — only when the question is on the host plane.
5. Multi-node sweep / full mode A bundle — only when cross-node comparison is the discriminator (drift, node-specific fault, unknown cause spanning planes).

Configuration provenance questions stop at rung 1–2 and do not enter the Phase 0–8 skeleton.

**Interactive vs assisted.** In a live session, climb the ladder one rung at a time — each answer decides the next. In assisted/offline mode the round trip costs customer time and trust: run **one bounded wide round** covering the question class's public faces (`reference/collector-selection.md` → Collection budget), and make a second request name the gap it fills.

## Step 0 — mode gate (diagnosis and inspection paths)

Ask the user to choose:

- **A (Diagnosis - Live)**: at least one live channel exists — a shell on target nodes, and/or a working kubeconfig. Kubeconfig-only is still live (API plane); host-plane evidence is then customer-assisted. Detail: `reference/phase0-intake.md` Step 0.1b.
- **B (Diagnosis - Offline)**: no live channel. Generate a one-shot bundle for the customer; analyze returned bundles.
- **C (Inspection)**: no active failure; proactive health inspection (巡检).

Default to **B** when unclear. Mode C skips symptom intake and enters `reference/inspection-mode.md` after collection.

## First move when a kubeconfig exists

Pull node logs through the kubelet `/logs/` endpoint **before** asking for SSH, offline bundles, or screenshots. It is read-only, covers every node the same way, and needs no shell on the host. Load `reference/node-log-channel.md` for commands and limits. Empty `dmesg` is not "no kernel errors"; `journal/` is binary and needs a host shell.

If there is no **working** kubeconfig yet — missing file, `server:` pointing at `localhost`/`127.0.0.1`, TLS failure after rewriting the address, or an unreachable endpoint — resolve it first with `reference/kubeconfig-access.md`: source → parse → loopback rewrite → TLS decision → reachability → permissions. Do not skip to SSH or offline bundles while the kubeconfig is merely unvalidated.

## Hard rules

- User answers are **hints**, not evidence. Verify against collected bundles; never ask the user to classify the root cause.
- Collection is **read-only**. Do not mutate customer systems during diagnosis.
- Compare failing nodes with healthy peers **before** deep-diving one node.
- Use `crictl info` / `containerd config dump` for effective runtime values, not raw config grep.
- Pod status ≠ service status: validate controller `spec.replicas` vs `status.readyReplicas` before accepting a reported Pod as evidence.
- For business failures, trace the failing request along the deployment's **actual** dependency chain; never assume a fixed middleware order or component list. The worked example in `examples/` illustrates the method, not a default sequence.
- Inspection mode produces a health report, not a root-cause analysis.
- `RuntimeReady=true` is liveness only, not configuration correctness. `SandboxChanged` is a symptom requiring upstream analysis.
- Stale Pods (`ContainerStatusUnknown` / `Evicted`, high AGE after a node restart) are GC lag, not active failures; classify and dismiss them explicitly.
- Separate generic Kubernetes facts from installer-specific behavior.
- Collectors follow the **three-layer rule** (`reference/collector-selection.md`): built in = primitives + fact discoverers (`scripts/lib/diag-lib.sh`, baseline modules); never built in = environment-specific *answers* (ports, paths, layouts, product/customer logic). Capture fully or derive from processes — never whitelists. Kubernetes has many installation methods; a module that assumes one is an optional increment, not the baseline.
- If fixed collectors cannot answer the current question, generate a targeted read-only script on the spot: source `scripts/lib/diag-lib.sh` for primitives/discoverers, write only the problem-specific logic, output under `$OUTDIR/dynamic/`. Details: `reference/important-rules.md` §16.
- **A one-shot script is written for an operator who cannot inspect anything and cannot be reached by you.** It must self-discover targets, verify every captured file (OK / EMPTY / FAILED with reason), never exit silently (every path ends with a plain-language summary + tarball), and never hide or swallow errors. Verify the script by inspection, dry-run with the target absent, and feeding real captured data — **never by building a test environment**. Details: §19, §22.
- **Read returned bundles at file level.** A listing's size column can show 0 bytes for a complete archive; use `tar -tvzf` or extract and `wc -c`, and compare with the bundle's own summary/manifest before concluding anything is empty. Details: §23.
- Analysis hints ("What to look for" / "Typical signs" lists) and `*-grep` files are **non-exhaustive navigation aids**, never whitelists or negative evidence. Read and search the full captures (`01-kubelet.log`, `03-containerd.log`, `11-dmesg.txt`, `journal.log`); absence of error lines never proves health. Details: `reference/important-rules.md` §20.

## When this skill does not fit the symptom

This file is a **floor, not a ceiling**. If the observed failure matches no rule, example, or checklist here, do not force it into an existing bucket:

1. State the observation with its locator (command output, file, line). Do not name a cause yet.
2. Enumerate candidate layers from the evidence, not from this file's taxonomy.
3. Choose the cheapest **read-only** probe that discriminates between the top two candidates, and run it.
4. Record what it ruled out; continue only while another probe can still change the conclusion.
5. If the symptom is still unexplained, say so, list the missing data and how each item would discriminate, and ask — do not invent a category.

**Evidence over documentation.** Collected evidence outranks any statement in this skill. If they conflict, the evidence wins; report the contradiction and, when reusable, record the gap (what the skill said, what the evidence showed) so the skill can be corrected after the case.

## Phase skeleton (diagnosis A/B)

0. Intake + collector selection + normalize bundles → `reference/phase0-intake.md`
1. Inventory, symptom validation (Pod ≠ service verdicts), timeline → `reference/analysis-playbook.md` "Pod Status ≠ Service Status Protocol"
2. Horizontal runtime diff (kubelet cgroupDriver, effective SystemdCgroup, containerd/runc versions, cgroup fs, CRI endpoint, CNI paths)
3. Kubelet / containerd restart chain
4. CNI, Service network, control-plane entrypoint
5. OS resources, kernel, time, external triggers
6. Ranked root-cause hypothesis matrix
7. Fix recommendation by blast radius
8. Postmortem (timeline with evidence locators, layered root cause — upper-layer cause / mid-layer mechanism / lower-layer trigger, diagnostic traps, fix, **prevention measures each tied to the specific evidence that justifies it**, reusable lessons)

**Fast path**: after the `/logs/` sweep, if one horizontal diff establishes a concrete cause with a locator and the fix is local/low-blast-radius, go to Phase 7 without forcing Phases 3–6. Do not take the fast path for multi-node, cross-service, wide-blast-radius, or mode C cases — the log sweep still applies, but the analysis goes through the normal phases.

## Deep-load routing — only on trigger

| Trigger | Load |
|---|---|
| Mode A/B intake, baseline questions, collector selection, business call chain | `reference/phase0-intake.md` |
| kubeconfig available / node syslog, kern.log, dmesg, restart timeline | `reference/node-log-channel.md` |
| No usable kubeconfig yet: default path vs upload, loopback `server:`, TLS/network failure, missing RBAC | `reference/kubeconfig-access.md` |
| User reports an abnormal Pod or service | `reference/analysis-playbook.md` (Pod Status ≠ Service Status Protocol) |
| Phase 2–7 detail, hypothesis matrix, fix protocol | `reference/analysis-playbook.md` |
| Mode C inspection | `reference/inspection-mode.md` |
| Full rule list before finalizing a report | `reference/important-rules.md` |
| Other per-topic knowledge | `collector-selection.md`, `component-specific-checks.md`, `diagnostic-file-map.md`, `industry-baseline.md`, `inspection-baseline.md`, `inspection-report-template.md`, `examples/redis-silent-failure.md` |
| Maintaining / trimming this skill (evaluation, deleting phase docs) | `reference/skill-evaluation.md` |

## Completion criteria

- Question class stated; mode chosen and stated when the diagnosis or inspection path is entered.
- Evidence table built from the cheapest sufficient source (defining artifact, API objects, `/logs/`, or normalized bundles); planes that were not needed are named as not needed, unreachable ones as gaps.
- Peer comparison and symptom validation recorded when the host plane or Pods are involved.
- Hypothesis or health score is evidence-backed with locators.
- Report includes fix or recommended actions; postmortem includes prevention measures.
