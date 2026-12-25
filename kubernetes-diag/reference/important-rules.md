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
16. **Dynamic collection is encouraged.** When analysis (Phase 2-7) reveals that fixed modules cannot answer the current question, generate a targeted script or command on the spot. Constraints only: (a) read-only; (b) bounded by timeout; (c) output goes to `$OUTDIR/dynamic/`; (d) mode A executes directly, mode B delivers per one-shot execution standard; (e) form is dictated by the specific problem — no fixed template; (f) **source `scripts/lib/diag-lib.sh` for primitives and fact-discoverers instead of re-writing `/proc` reads or output wrappers** — only the problem-specific logic (layer 3) is generated; (g) **a generated script must be executed once (real or simulated target) before delivery, not only syntax-checked** — `bash -n` passes on eval quoting bugs that only a real run exposes.
17. **Business failures: follow the actual dependency chain, never a fixed component order.** When Pods and Services look healthy but a business operation fails, verify controller/service readiness, then trace the failing request through the dependencies that deployment actually uses. Silent failures (successful responses with missing data, no exceptions, no ERROR logs) are one failure class to check, but component lists and their order vary per system. The Redis case in `examples/redis-silent-failure.md` illustrates the method, not a recommended sequence. See [Step 0.6](#step-06-business-call-chain-and-component-dependency-analysis).
18. **Reported success is not evidence.** When any layer (operator phase, tool exit code, metadata object) reports success but the physical artifact or observed state contradicts it, treat the artifact as ground truth and dissect the trust chain layer by layer. Business-vertical pattern libraries (specific products, gateways, backup stacks) live in their own skills or project docs — never inside this generic skill.
19. **Generated one-shot scripts must auto-discover and speak plainly.** Scripts handed to non-expert operators must fuzzy-discover all targets themselves (never require exact Pod/namespace/term knowledge), bound every command with a timeout, and print verdicts in non-technical language. The human's only job is to run the script and return the whole output. Business-vertical scripts belong to the owning product/project skill or repo, not here.
20. **Non-exhaustive evidence, full logs over grep indexes.** Every "What to look for" / "Typical signs" list and every `*-grep.log` / `*-grep.txt` file is a navigation aid, never a whitelist of failure modes and never negative evidence. Confirm and follow up in full captures (`01-kubelet.log`, `03-containerd.log`, `11-dmesg.txt`, `journal.log`). Keyword absence proves nothing — silent failures emit zero error lines (rule 17).
