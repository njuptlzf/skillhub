## Important Rules

1. Ask Step 0.1 mode and access first. Do not skip.
2. Baseline facts only. Never make the user classify the root cause.
3. User answers are hints. Collected evidence is truth.
4. Compare peer nodes horizontally before deep-diving one node.
5. `crictl info` and `containerd config dump` for effective runtime values, not raw config grep.
6. `RuntimeReady=true` means liveness only, not configuration correctness.
7. `SandboxChanged` is a symptom requiring upstream analysis.
8. Separate generic Kubernetes facts from installer-specific behavior.
9. When deployment type or runtime is unknown, collect more, not fewer, read-only modules.
10. Collectors can be modular. Analysis must converge to one workflow.
11. Prefer evidence tables over narrative guesses.
12. Do not mutate customer systems during diagnosis.
13. **Pod status ≠ service status.** A non-Running Pod is a hypothesis, not a fact. Always verify controller replicas before accepting it as evidence of failure.
14. **Stale Pods are not incidents.** `ContainerStatusUnknown` or `Evicted` Pods with high AGE after node restarts are garbage-collection lag, not active failures. Classify and dismiss them explicitly.
15. **Inspection mode produces a health report, not a root-cause analysis.** Do not force-fit inspection findings into the diagnosis Phase 1-8 flow.
16. **Dynamic collection is encouraged.** When analysis (Phase 2-7) reveals that fixed modules cannot answer the current question, generate a targeted script or command on the spot. Constraints only: (a) read-only; (b) bounded by timeout; (c) output goes to `$OUTDIR/dynamic/`; (d) mode A executes directly, mode B delivers per one-shot execution standard; (e) form is dictated by the specific problem — no fixed template.
17. **Middleware-first for business failures.** When all Pods are Running and healthy but a business operation fails, trace the call chain and check middleware dependencies (Redis → DB → MQ → ZK) before investigating infrastructure. Middleware failures often produce silent failures — HTTP 200 with null payload, no exceptions, no ERROR logs. See [Step 0.6](#step-06-business-call-chain-and-component-dependency-analysis).
