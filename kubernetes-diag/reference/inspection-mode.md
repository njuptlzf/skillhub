## Phase I: Inspection Mode (mode C only)

When the user selected mode C (no active failure), follow this path instead of Phase 1-8.

### Phase I-1: Full-spectrum collection

Run the default collector set (all modules). No symptom-based filtering.

### Phase I-2: Baseline comparison

Use [inspection-baseline.md](reference/inspection-baseline.md) to score each dimension:

1. Runtime config consistency across nodes (horizontal diff).
2. Certificate expiry (warn < 30d, critical < 7d).
3. Resource pressure (disk > 80%, memory > 90%, IO wait > 30%).
4. Time sync drift (offset > 100ms).
5. Container restart anomalies (ATTEMPT growing without active failure).
6. CNI/Service network integrity.
7. etcd cluster health (member list, endpoint health, db size).
8. Package version consistency across nodes.
9. Stale/orphan Pod inventory.

### Phase I-3: Inspection report

Use [inspection-report-template.md](reference/inspection-report-template.md).

Output a health score (0-100), risk items by severity, and recommended actions.

Do NOT produce a root-cause analysis or postmortem for inspection mode.

