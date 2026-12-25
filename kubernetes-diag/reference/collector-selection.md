# Collector Selection Map

Translate deployment type, runtime, symptoms, and user hints into which collector modules to run.

## Three-layer rule (what may be built in vs. generated)

| Layer | What | Where | Why |
|---|---|---|---|
| 1 — primitives | stable operations: `journalctl -u`, `crictl ps/logs/info`, `ss -tlnp`, full `iptables-save`, `/proc` reads, `kubectl get/describe/logs` | `scripts/lib/diag-lib.sh` (`run()` wrapper) + `diag-core.sh` | unchanged for years; no environment assumptions |
| 2 — discoverers | read FACTS from the host: process pids by exe, cmdline flags, env, effective etcd settings, apiserver `--etcd-servers`, runtime/deployment detection | `scripts/lib/diag-lib.sh` | must not be re-invented per case — a wrong `/proc` read yields empty output that is indistinguishable from "process absent" |
| 3 — answers | anything specific to one product, installer, gateway, customer or failure signature | **generated per case** (rule §16), sourcing the lib for layers 1–2 | built-in answers go stale (ports, paths, layouts differ per environment) and turn the skill into a junk drawer |

Test for any built-in piece: *would it run unchanged in the next, different environment?* Yes → layer 1/2. No → generate it.

Collector design constraint (layers 1–2): **full capture or fact discovery, never whitelists.** Do not `grep` for a port list, a Service CIDR, or a set of "conventional" paths — enumerate everything small (listening sockets, nat table, processes) and derive everything else (etcd data-dir from `--data-dir`/`ETCD_DATA_DIR`, kubelet config path from its cmdline). Keyword grep files such as `01c-kubelet-grep.log` or `journal-grep.log` are permitted only as **optional navigation indexes generated alongside full captures** (`01-kubelet.log`, `journal.log`) — they never filter what is captured, and their non-match never proves absence of a fault. Kubernetes can be installed many ways (kubeadm, k3s, rke2, kubespray, managed, custom binaries), and etcd may be local, in a dedicated node pool, or a remote cluster; ports, storage paths and TLS material are all configurable.

## Rules

- Unknown → run the full baseline plus every increment; never a reduced bundle.
- All modules are read-only.
- User-discovered hints are clues, not replacement for modules.
- Collectors produce normalized output into one bundle directory (`diag-bundle.sh`).
- **API-only vs host-shell access gates module choice**: with kubeconfig only, host-level modules cannot run — collect node facts via `kubectl get nodes -o json` and pod-internal views via `kubectl exec`, ask the customer to run the host collector bundle once (assisted), merge it, and state host-plane blind spots as evidence gaps. Never mix host-shell commands into an API-only script.
- **Kubeconfig available → run the in-cluster channel first** (Step 0.7: `kubectl get --raw /api/v1/nodes/<node>/proxy/logs/{syslog,kern.log}`). It needs no host access, is read-only, and covers every node identically; only the module bundle (which needs a host shell) can add `/proc`, mount table, `crictl`, `containerd config dump`, and binary journald.

## Collection budget — one wide bounded round

In assisted/offline mode the expensive resource is the customer's time, not node I/O: a second request costs a day of latency and credibility. So collect **wide in dimensions, bounded in volume, once** instead of narrow-and-repeat. Breadth of static reads is cheap; the cost comes from repetition, unbounded output, and fan-out.

**What "wide" means — collect every face the question class plausibly needs, in the same pass:**

| Question class | First-round faces | Skip |
|---|---|---|
| Config provenance (where does this value come from) | defining artifact (Helm values/manifest, bootstrap Job args, ConfigMap/Secret, platform component config), then the workload's API objects | host journald, node dumps — they cannot contain platform-side defaults |
| Node runtime fault | the full baseline bundle | — |
| Business request failure | API objects + Service/EndpointSlice + app container logs; one node baseline only if the failure is node-local | unrelated nodes |
| Capacity / inspection | inventory (nodes, pods `-A`, events `-A`, resource totals) | per-unit journals unless a symptom exists |

**What "bounded" means — already enforced by the scripts, keep it that way:**

- every command: `timeout` (default 120 s, `DIAG_TIMEOUT`) with `--kill-after=5`; run under `nice` so a busy node keeps priority
- journald: always `--since/--until` (default window 8 h), never a full export; widen to 24 h once only when the fault is intermittent and older than the window — state why
- container logs: `--tail=3000` (node) / `--tail=5000` (Pod)
- kubectl: `--request-timeout=10s`; no `--watch`, no `get all -A` describe sweep
- crictl: single snapshots (`info`, `ps -a`, `stats -a`), no polling loops
- disk: `du` only on named directories at depth 1, never `du /`
- etcd: read-only status probes; no snapshot, defrag, or compact

**Sequencing across nodes:** one representative node first (master, or the node showing the symptom). Add peers **sequentially** only when the hypothesis needs horizontal comparison — never fan out N nodes at once.

**The second round:** legitimate only when a named gap blocks the conclusion. Send one exact command with its rationale, not the bundle again. A bundle that returns with `### command exited with status 124` tells you which face timed out — widen that one command's budget deliberately, not the whole run.

**Presenting it:** one read-only command, fixed runtime (a few minutes), tarball plus `00-preflight.txt` (host/tool/kubeconfig probe), `00-manifest.txt` (per-item rc, bytes, duration) and a final `COLLECTED n/N` line. Item failure is a recorded gap — continue; zero usable content is `BUNDLE INVALID` (exit 2) and the operator sends the preflight, not the bundle. A bundle that cannot say whether it is valid is not a deliverable.

## Baseline — always run (assume nothing about the deployment)

| Module | Collects |
|---|---|
| `diag-core.sh` | runtime summary (versions, cgroup fs, kubelet config path derived from its cmdline, full unfiltered `crictl info`), kubelet full logs + grep index/status, host baseline (cpu/mem/disk/`/var/lib` ranked by size/dmesg/time sync/net drops/cron/timers/package history), CNI state (`/etc/cni/net.d` + plugin tokens derived from it + non-init network namespaces), full service-proxy state (all listening ports, ipvs, full nat table), kube-proxy and fact-discovered CNI container logs |
| `diag-etcd.sh` | deployment-agnostic etcd discovery: local etcd process (flags → `ETCD_*` env) → local apiserver `--etcd-servers` (+ TLS flags) → none. Loopback endpoint = local (crictl fallback); non-loopback = **REMOTE etcd cluster** (read-only probe, labelled). `member list / health / status` with derived TLS; effective data-dir size; `/var/lib` ranked as context only |

## Optional increments — run only when detected (never replace the baseline)

These add installer-conventional paths and logs on top of the baseline. They encode **one** way of installing Kubernetes and apply to nothing else; the bundle entry point detects the deployment/runtime and decides. `INSPECT_ALL=1` forces all.

| Module | Run when |
|---|---|
| `diag-containerd.sh` | runtime detected as containerd (or unknown) |
| `diag-docker.sh` | runtime detected as docker, or `cri-dockerd` present |
| `diag-kubeadm-controlplane.sh` | `/etc/kubernetes/manifests` or `kubelet.conf` present (kubeadm-style) |
| `diag-k3s.sh` | k3s detected |

## On-demand deep dives (any deployment)

| Module | When |
|---|---|
| `diag-k8s-resource.sh <type> <pattern> [ns]` | any specific Pod, Deployment, DaemonSet, StatefulSet, Service named by user; fuzzy match across namespaces, walks the ownerReferences chain, pulls container logs |
| `diag-systemd-service.sh <pattern>` | any specific systemd service named by user |

## By symptom

| Symptom | Primary evidence |
|---|---|
| Pod sandbox network failures, Service ClusterIP unreachable, DNS failures | `diag-core.sh` (CNI + service proxy state); CNI process list tells which plugin is actually running |
| control-plane / etcd / apiserver startup failures | `diag-etcd.sh`; `20b-etcd-topology.txt` shows whether etcd is local or remote and how apiserver reaches it |
| node NotReady, PLEG, sandbox churn | `diag-core.sh` kubelet section + runtime increment |

## Default collector set (offline, unknown cluster)

`diag-bundle.sh` runs `diag-core.sh` + `diag-etcd.sh` and adds every detected increment. For a fully unknown cluster set `INSPECT_ALL=1` to force all increments plus a `kubectl` cluster inventory.

## Scope note

This file is generic Kubernetes. Project-specific or installer-specific checks are NOT listed in the default set. When evidence shows an installer-specific component (a non-standard apiserver entrypoint, a bundled proxy), take the design facts from that installer's own skill/docs; this skill only collects.
