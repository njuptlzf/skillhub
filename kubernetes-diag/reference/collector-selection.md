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
