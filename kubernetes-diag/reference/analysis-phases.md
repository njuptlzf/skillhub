## Phase 2: Horizontal Runtime Diff

> **Status: frozen** until the evaluation gate in `skill-evaluation.md` fires — do not delete or rewrite based on impression.

Always compare failing node against healthy peers.

Mandatory diff fields: kubelet cgroupDriver, effective SystemdCgroup, containerd version, runc version, cgroup filesystem, CRI endpoint, CNI config paths.

Use `crictl info` or `containerd config dump` for effective values. Do not rely on raw grep of config files. (These come from a host shell or mode B bundle — the Step 0.7 `/logs/` channel cannot provide them.)

## Phase 3: Kubelet and Containerd Restart Chain

Trace whether containers exit by themselves or are killed by kubelet/containerd.

Start with the Step 0.7 `/logs/` channel: the `kubelet[<pid>]` prefix yields the restart timeline, and `systemd[1]` mount/slice lines yield the volume + sandbox kill chain — usually enough to classify before touching a shell.

Interpretation rules:

- `received signal; shutting down` in etcd usually means external SIGTERM.
- `SandboxChanged`, `No ready sandbox`, `KillPod: true` point to kubelet sandbox reconciliation.
- Growing `ATTEMPT` across unrelated containers means node/runtime-level churn.

## Phase 4: CNI, Service Network, and Control-Plane Entrypoint

Verify cni0, flannel.1, subnet.env, kube-proxy, IPVS/iptables, and Service VIP reachability.

Only test for project-specific control-plane entrypoints when user evidence or collected data confirms that deployment model.

## Phase 5: OS Resource, Kernel, Time, and External Trigger Checks

Rule in/out host-level causes only with concrete evidence: OOM killer, hung task, filesystem readonly, severe IO errors, large time jumps.

## Phase 6: Root Cause Hypothesis Matrix

Output a ranked table. Hypothesis classes: runtime/cgroup drift, sandbox state corruption, CNI mismatch, service proxy failure, control-plane entrypoint failure, OS/kernel/resource/time issue, external automation or package change.

## Phase 7: Fix Recommendation

By blast radius: effective config repair, restart, CNI repair, controlled reset/rejoin, node rebuild.

## Phase 8: Postmortem Report

Use [postmortem-template.md](reference/postmortem-template.md). **Must include all of:** timeline, evidence table, root cause (layered), why earlier signals were missed, fix actions, **prevention measures** (mandatory), and reusable lessons. The Prevention section must propose concrete process/tooling/config changes that would have prevented or detected this failure earlier. Do not skip or leave it generic — each preventive action must reference the specific evidence that justifies it.

