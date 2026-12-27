# Diagnostic File Map

This reference maps diagnostic bundle output files to concrete analysis tasks. Use it after bundles from all relevant nodes have been normalized into `node-diag-<hostname>-<timestamp>/` directories.

Only generic Kubernetes files are listed here. Project-specific or installer-specific files are described in `component-specific-checks.md`.

> **Non-exhaustive / full-capture-first rule:**
> - Every `What to look for` list below is a set of **starting hints, not a whitelist of failure modes**. A symptom that matches none of the listed strings is normal — analyze it from the full logs and state, not from keyword absence.
> - `01c-kubelet-grep.log`, `03b-containerd-grep.log`, `11b-dmesg-grep.txt`, and `journal-grep.log` (from `diag-systemd-service.sh`) are **navigation indexes over full captures**, not primary evidence and not filters on what gets collected. Always confirm against and fall back to the full files: `01-kubelet.log`, `03-containerd.log`, `11-dmesg.txt`, `journal.log`.
> - **Absence of `error` / `fail` lines does not prove health.** Silent failures (for example Redis returning null data while logging nothing — see `examples/redis-silent-failure.md`) leave error-greps completely empty. When logs are quiet but users report a fault, trace dependencies and run targeted read-only probes (`important-rules.md` §16, `phase0-intake.md` Step 0.6).

## 00-runtime-summary.txt

### What to look for
- cgroup filesystem, usually `cgroup2fs` on modern Linux.
- kubelet `cgroupDriver`.
- containerd and runc versions.
- effective `SystemdCgroup` from `crictl info` and `containerd config dump`.
- CRI endpoint, rootDir, stateDir, CNI config paths.

### Horizontal comparison
Compare failing node against healthy peers. A single differing runtime field on the failing node is high-signal.

### Warning signals
- Failing node `SystemdCgroup=false`, healthy peers `true`.
- Different containerd major version or config format.
- Different CRI endpoint path.
- Different CNI conf_dir/bin_dirs.

## 01-kubelet.log (full capture — primary evidence) / 01c-kubelet-grep.log (navigation index only)

`01-kubelet.log` is the complete kubelet journal for the window. `01c-kubelet-grep.log` is a semantic severity/signal filter (`error|warn|fail|timeout|...`, `-C2` context) of it for quick scanning: use it to jump to candidates, then read surrounding context in `01-kubelet.log`. Like every severity filter, it misses silent anomalies that emit no severity words — do not conclude a failure is absent because it is absent from `01c`.

### What to look for
- `SandboxChanged`
- `No ready sandbox`
- `CreatePodSandbox`
- `StopPodSandbox`
- `Killing container`
- `PLEG is not healthy`
- probe failures and `BackOff`
- `failed to setup network`

### Interpretation
These logs show kubelet's decision. If kubelet says `KillPod: true` or `SandboxChanged`, container exit is usually orchestration-driven, not app-driven.

### Case pattern
`SandboxChanged` plus many unrelated containers restarting indicates node/runtime-level churn.

## 02-kubelet-status.txt

### What to look for
- kubelet service active state.
- `NRestarts`.
- service restart timestamps.

### Interpretation
If kubelet itself restarts frequently, prioritize systemd/unit/resource issues. If kubelet is stable but Pods churn, prioritize runtime/sandbox/CNI state.

## 03-containerd.log (full capture — primary evidence) / 03b-containerd-grep.log (navigation index only)

### What to look for
- `StopContainer`
- `StopPodSandbox`
- `exit_status`
- `shim disconnected`
- cgroup errors
- timeout/deadline/OOM/panic

### Interpretation
- `exit_status:143` means SIGTERM.
- `exit_status:137` often means SIGKILL or forced sandbox teardown.
- Stop events aligned with kubelet `Killing container` confirm kubelet/containerd-driven exits.

## 04-containerd-status.txt

### What to look for
- containerd service active state.
- `NRestarts`.

### Interpretation
If containerd service is stable while containers restart, do not call it a containerd daemon crash. Look at CRI reconciliation and kubelet decisions.

## 05-crictl-restart-pattern.txt / 17-crictl-ps-a.txt

### What to look for
- container `ATTEMPT` counts.
- created timestamps.
- Running vs Exited distribution.
- whether many unrelated components restart together.

### Interpretation
- One app restarting points to app/container issue.
- etcd, apiserver, flannel, kube-proxy, node-exporter all increasing attempts points to node/runtime-level issue.

## 06-vmstat.txt / 07-mpstat.txt / 08-uptime.txt / 10-lscpu.txt

### What to look for
- CPU steal time `st`.
- run queue and load.
- CPU topology after VM changes.
- uptime relative to incident time.

### Interpretation
High steal or severe CPU starvation can explain timeouts, but not persistent `SystemdCgroup` mismatch. Treat CPU pressure as contributing evidence unless logs show direct scheduling failure.

## 09-hostnamectl.txt

### What to look for
- OS version.
- kernel version.
- virtualization platform.
- hostname consistency.

### Interpretation
Use it for environment inventory and to compare node versions.

## 11-dmesg.txt (full ring buffer — primary evidence) / 11b-dmesg-grep.txt (navigation index only)

`dmesg -T` can also be restricted by kernel `dmesg_restrict` or ring-buffer wraparound; note those limits explicitly rather than concluding "no kernel errors" when `11-dmesg.txt` is empty.

### What to look for
- OOM killer.
- soft lockup / hung task.
- filesystem readonly.
- disk I/O errors.
- kernel panic.

### Interpretation
Do not blame OS/kernel without these signals.

## 12-free.txt / 13-df.txt / 13b-du-var-lib.txt / 14-iostat.txt

### What to look for
- memory pressure.
- disk full.
- the largest directories under `/var/lib` and `/var` (ranked; no deployment layout is assumed — etcd/containerd/kubelet/CNI paths differ by installer and are configurable). Confirm which process owns a large directory from `20b-etcd-topology.txt` (effective `--data-dir`) before attributing it.
- disk latency and utilization.

### Interpretation
Disk full or high I/O wait can break etcd/containerd. If clean, keep focus on runtime/CNI/control-plane chain.

## 15-timedatectl.txt / 16-chronyc-tracking.txt / 16b-chronyc-sources.txt

### What to look for
- time sync enabled.
- large offset.
- unstable sources.

### Interpretation
Large time jumps can break TLS, etcd elections, leases, and apiserver readiness.

## 18-crictl-stats.txt

### What to look for
- per-container CPU/memory.
- runaway component.

### Interpretation
Useful for resource pressure, not primary for config drift.

## 19-crictl-info.txt / 19c-containerd-config-dump.txt

`19-crictl-info.txt` is full `crictl info` (also embedded unfiltered at the bottom of `00-runtime-summary.txt` so non-containerd CRI runtimes have it too). `19c-containerd-config-dump.txt` is full effective `containerd config dump` (not truncated to a single field).

### What to look for
- `RuntimeReady`, `NetworkReady`.
- `defaultRuntimeName`.
- `runtimeType`.
- `options.SystemdCgroup`.
- `containerdEndpoint`.
- `rootDir`, `stateDir`.
- CNI plugin config.

### Horizontal comparison
This is one of the most important files. Compare effective runtime config across all peer nodes.

### Warning signals
- Failing node `SystemdCgroup=false`, peers `true`.
- Runtime type or endpoint differs.
- CNI config paths differ.

### Rule
`RuntimeReady=true` only means the runtime responds. It does not mean runtime config matches kubelet or peer nodes.

## 20-etcd-container.log / 20b-etcd-topology.txt / etcd-member-list.txt / etcd-data-size.txt / etcd-ports.txt

### Topology first (20b)
`20b-etcd-topology.txt` is produced by discovery, not assumption, and works for any installation (kubeadm, k3s, rke2, kubespray, managed, external binaries):
- local etcd processes (located by executable, not by path) with exe, cwd, cmdline, `ETCD_*` env, and the **effective** values for `--data-dir`, `--listen-client-urls`, TLS files (flag wins over env).
- local apiserver processes and their `--etcd-servers` / `--etcd-cafile` / `--etcd-certfile` / `--etcd-keyfile` — this is how a **remote etcd cluster** is detected (no etcd process on this node, apiserver points elsewhere).
- Read the `[mode: local|remote|none]` line in `etcd-member-list.txt` before interpreting anything else: a node with `mode: remote` legitimately has no etcd data dir locally; `mode: none` means neither etcd nor apiserver is visible here (worker node, or hidden pid namespace — state this as an evidence gap).

### What to look for
- backend open/recover.
- corruption check.
- peer activity.
- `ready to serve client requests`.
- `received signal; shutting down`.
- `etcd-member-list.txt`: member table, `is healthy`, leader/raft terms — produced with the discovered endpoint and TLS material; the header records the endpoint **source** (process / apiserver / fallback).
- `etcd-data-size.txt`: the size of the **effective** data dir. If it says the dir is not visible from the host mount namespace (etcd in a container), the ranked `/var/lib` entries below it are other processes' data, not this etcd's.

### Interpretation
If etcd reaches ready and then receives SIGTERM, etcd data is probably not the root cause. Trace kubelet/containerd stop events.

## 20-kube-proxy-container.log

### What to look for
- kube-proxy mode: iptables/IPVS/nftables.
- apiserver connection errors.
- IPVS module errors.
- sync proxy rules errors.

### Interpretation
If Service ClusterIP is unreachable, kube-proxy log is primary evidence.

## 20-cni-containers.log

Logs (`--tail=3000` per container, last 30s per container fetch) of CNI containers **discovered from facts**: candidate plugin tokens (`type`/`name`, minus generic meta-plugin names) are read from `/etc/cni/net.d/*.conf*` and matched (together with the generic string `cni`) against image/container/pod names in `crictl ps -a`. The exact regex and every matched container are printed in the file header. If a custom CNI container matches none of these tokens, find it in full `crictl ps -a` and read its logs directly — non-match here is not evidence CNI is absent. Read `24c-cni-state.txt` first to see which plugin is actually configured.

### What to look for (flannel example)
- inClusterConfig access to apiserver.
- PodCIDR / subnet manager errors.
- `/run/flannel/subnet.env` creation.

### Interpretation
`subnet.env` missing can be cause for ordinary Pod sandbox failures, but often result of flannel not reaching apiserver.

## 21-kubectl-SKIPPED-see-note.txt / 21-23b kubectl files

### What to look for
- whether local apiserver was reachable.
- Node conditions.
- Pod events.
- `SandboxChanged`, `BackOff`, `Unhealthy` events.

### Interpretation
If local apiserver is skipped on failing master but works from healthy master, collect node/pod descriptions from healthy peer.

## 24-ip-link-stats.txt / 24b-ethtool-stats.txt

### What to look for
- network interface drops/errors.
- cni0/flannel.1/kube-ipvs0 existence.

### Interpretation
Use to distinguish packet loss/NIC errors from kube-proxy/CNI configuration problems.

## 24c-cni-state.txt

### What to look for
- `/etc/cni/net.d` contents.
- the CNI plugins that are actually configured (read from the conflist files) and the CNI-related processes running.
- interface addresses (`cni0`/`flannel.1`/`cali*`/`cilium*` — whichever exist).

### Interpretation
Compare node PodCIDR to the plugin's bridge address when one exists. Mismatch is direct CNI state evidence.

## 24d-service-proxy-state.txt

### What to look for
- Full listening-port table (`ss -tlnp`): compare what is actually listening against what the kube-proxy logs try to reach; the apiserver entrypoint may be 6443, a local proxy, or an installer-specific port — never assume a fixed port list.
- IPVS modules.
- `kube-ipvs0`.
- `/proc/net/ip_vs`.
- Full `iptables-save -t nat`: the Service CIDR is whatever the cluster actually uses (read it from the rules), not a fixed `10.96.x`.

### Interpretation
Use when Service ClusterIP (e.g. the `kubernetes` Service) times out. A refused connection to a port that nothing listens on is direct evidence of a missing entrypoint component — identify the component by the port's owner, not by a preconceived list.

## 25-crontabs.txt / 25b-systemd-timers.txt / 25c-package-history.txt

### What to look for
- external scheduled scripts.
- package upgrade/install history.
- containerd/runc/kubelet config timestamps.

### Interpretation
Use to find customer changes, unattended upgrades, manual package installs, or automation overwriting runtime config.
