### Step 1.4: User-reported symptom validation

> **Status: frozen** until the evaluation gate in `skill-evaluation.md` fires — do not delete or rewrite based on impression.

User-reported abnormal Pods or services are **hypotheses to verify**, not confirmed facts.

Before accepting a user-reported Pod as evidence of service failure:

1. Check the owning controller (Deployment/ReplicaSet/DaemonSet/StatefulSet) `spec.replicas` vs `status.readyReplicas`.
2. Determine if the Pod is an orphan or historical residue:
   - `ContainerStatusUnknown` + high AGE + node reboot history = stale Pod not yet garbage-collected.
   - `deletionTimestamp` set = already terminating.
   - ATTEMPT count far exceeding peers with same AGE = sandbox churn residue.
3. Verify actual service availability: are there enough Running+Ready replicas to satisfy the controller's desired count?
4. Output a verdict per reported Pod:

```text
Pod: <ns>/<name>
Status: <phase> / <container statuses>
Controller: <kind>/<name>, desired=<N>, ready=<M>
Verdict: [STALE - safe to delete] | [ACTIVE FAILURE - requires diagnosis] | [TRANSIENT - monitor]
Reason: <one-line evidence-based explanation>
```

Rules:

- A single non-Running Pod in a ReplicaSet with sufficient healthy replicas does NOT constitute a service failure.
- `ContainerStatusUnknown` after node restart means kubelet lost container state; it is not a crash.
- Never present stale Pods as root cause evidence. Present them as "observed, assessed, non-impacting".

