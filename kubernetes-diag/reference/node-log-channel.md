### Step 0.7: Node log channel — kubelet `/logs/` (preferred, works across all nodes)

When a kubeconfig is available, **pull node logs through the kubelet API before** asking for SSH access, offline bundles, or customer screenshots. It is read-only, hits every node the same way, and needs no shell on the host.

`available` means **validated**: the file parses, `server:` is not a loopback address, TLS and network succeed, and `kubectl auth can-i get nodes/log` allows the sweep. If any of that fails, run `reference/kubeconfig-access.md` first.

```bash
N=v-pers-node2.example.net
# 1) List what the endpoint exposes (root = that node's /var/log)
kubectl get --raw "/api/v1/nodes/$N/proxy/logs/"
# 2) Pull specific files
TMO="timeout 60"
$TMO kubectl get --raw "/api/v1/nodes/$N/proxy/logs/syslog"   > /tmp/syslog-$N.txt   2>/dev/null
$TMO kubectl get --raw "/api/v1/nodes/$N/proxy/logs/kern.log" > /tmp/kern-$N.txt     2>/dev/null
$TMO kubectl get --raw "/api/v1/nodes/$N/proxy/logs/dmesg"    > /tmp/dmesg-$N.txt    2>/dev/null
# 3) Horizontal sweep over every node (build the per-node evidence table from this)
for N in $(kubectl get nodes -o name | sed 's#node/##'); do
  $TMO kubectl get --raw "/api/v1/nodes/$N/proxy/logs/syslog" 2>/dev/null > /tmp/syslog-$N.txt || echo "skip $N"
done
```

**Facts and limits (verify, do not assume):**

- Root of the endpoint is the node's `/var/log`. Text files work (`syslog`, `kern.log`, `messages`, `dpkg.log`, `apt/`), including rotated `*.1` / `*.gz` entries listed by the index.
- `dmesg` is frequently served **empty** (kernel `dmesg_restrict` / restricted view). Fall back to `syslog` + `kern.log`; never conclude "no kernel errors" from an empty `dmesg`.
- `journal/` is **binary** journald and cannot be read through `--raw`. Use the syslog text mirror; real `journalctl -u kubelet --since ...` still needs a host shell or mode B.
- The endpoint exposes **no** `/proc`, `/var/lib/kubelet`, mount table, `crictl`, or `containerd config dump`. If the question needs those, say so explicitly and escalate to SSH / offline bundle — do not silently substitute `grep` of this endpoint for missing evidence.
- Requires RBAC `nodes/log` (cluster-admin has it). `Forbidden` and "empty file" are different conclusions — distinguish them.
- Always bound with `timeout` and redirect `2>/dev/null` (kubectl warnings otherwise pollute stdout).

**Grep recipes that pay off (non-exhaustive starting points — run them on already-pulled full logs, never as a substitute for scanning the full files when symptoms remain unexplained):**

```bash
# kubelet volume lifecycle — decisive trail for ContainerCreating / mount issues
grep -nE "VerifyControllerAttachedVolume|MountVolume.SetUp|UnmountVolume|Volume detached|failed to process volumes" /tmp/syslog-$N.txt
# systemd mount-unit lifecycle (unit name embeds pod UID + PV name)
grep -nE "volumes-kubernetes\.io|volume-subpaths" /tmp/syslog-$N.txt
# kubelet / containerd restart timeline (PID lives in the klog prefix)
grep -nE "kubelet\[[0-9]+\]|containerd\[[0-9]+\]" /tmp/syslog-$N.txt | awk '{print $1,$2,$3,$5}' | uniq -c | head
# storage / kernel / OS faults
grep -Ein "nfs|Stale|not responding|hung task|blocked for more than|I/O error|oom-kill|EXT4-fs error|read-only" /tmp/kern-$N.txt /tmp/syslog-$N.txt | tail -40
```

**Interpretation rules:**

- A volume mount unit that only ever shows `Deactivated successfully` and **no create/start attempt** proves kubelet never reached `mount(2)` — the fault is above the mount layer (volume tracking, attach/mount bookkeeping, unique-volume-name collision), **not** the storage backend. Never read `context deadline exceeded` as "NFS/CSI is slow".
- Absence of `mount.nfs` / `not responding` / `Stale file handle` in the grepped window while other Pods mount the same PV fine is **weak supporting evidence only, never proof by itself** (NFS errors can be logged in different wording or sit outside the time window). Confirm with a full-log scan around the failure window and a live read inside a Pod on the same node before ruling out a storage-server fault (`kubectl exec ... -- timeout 3 ls <mountPath>`, `stat -f` → `Type: nfs`).
- A changed PID in `kubelet[<pid>]` is a kubelet restart. Correlate it with the failure window to prove or disprove "a restart will fix it" — a failure that survives the restart is not transient.
- `/logs/pods/` lists per-pod container log files; prefer `kubectl logs` for container output and reserve this endpoint for **node-level** evidence.
