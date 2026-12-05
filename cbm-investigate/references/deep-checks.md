# Deep checks — load only when the routing trigger fires

These rules are deliberately out of `SKILL.md`. The main file is a resolver: always thin, deep knowledge loaded on demand. Do not run every section; load the one whose trigger matched.

## General rules — config-field search or cross-repo claim

**Tool names are hints, not contracts.** Names were verified against codebase-memory-mcp 0.12.1; the authoritative capability set is the live `tools/list`. If a named tool is absent, match on the capability the step names and say which substitution was made. Do not fall back to Grep for in-scope targets.

**Cross-repo is not a graph traversal.** `search_graph` / `trace_path` are scoped to one indexed project. `cross-repo-intelligence` resolves service-boundary edges only (HTTP / async / gRPC / GraphQL / tRPC). Dependency imports, `require(expr)` and plugin registries have no edge; a library-and-its-host pair measures zero regardless of coupling. Even an `HTTP_CALLS` edge stops at a local `__route__ANY__` stub — each hop needs a locator on both sides and must be reported as stitched, not followed. See `codebase-impact-analysis` `references/workflows.md` Workflow 5.

**Cross-file-type search.** When searching a configuration field name or value, cover source, `.sql`, `.yaml`/`.json`, and template syntax (`{{.}}`, `${…}`, Jinja). Searching only source misses template-defined values. With `search_code`, never pass a single-extension `file_pattern` as the only filter — run at least one unrestricted search.

## 1.1 — Anti-anchoring with value lifecycle tracing

**Trigger:** about to blame one merge function, filter, or guard clause.

Ask: "Is the value already wrong BEFORE it reaches this point?" Answer all three:

- **定义 (Definition):** Where is the value produced? Search all file types. Is it a template variable, system parameter, default, or seed data? What does it resolve to in this scenario?
- **传递 (Transformation):** Every render / merge / override / filter step between definition and observation, with priority order — does a later step override an earlier one?
- **重新生成 (Re-generation):** Does a re-render step overwrite the saved value with a definition-time default?
- **Conclusion:** If the definition already produces the wrong value, or re-generation overrides it, the downstream suspect is not the root cause. Move upstream.

## 1.5 — Early impact gate

**Trigger:** about to dismiss a gap because a guard exists on one consumer path.

Run `trace_path(direction="inbound")` on the function whose output carries the gap, not on the upstream function, and verify **every** consumer has the guard. If any lacks it, the gap is real. Cross-project chains require per-project index freshness checks (codebase-impact-analysis Step 0b-multi); stop at one project only if the chain truly ends there. See "Protection coverage verification" in `codebase-impact-analysis` `references/analysis-rules.md`.

## 1.6 — Handoff promise verification

**Trigger:** a state S tells the user or code to perform action A — an error message, warning modal, notice, or "run X to recover" guidance. A call graph cannot connect a prose recommendation to its implementation.

- Run `trace_path(direction="outbound")` from **both** the predicate that fires the message and the action it points to, down to data-access leaves, and diff the leaf sets. Same entity described differently must read the same pool; disjoint pools = broken contract.
- Check durability: do A's write leaves match the recovery path's read leaves? If recovery scans only live objects while S has none, the fix evaporates on restart. State the doubt, do not assume it away.
- Write **one** seam test that constructs S then runs A end-to-end. Per-function happy-path tests do not catch this class (observed escape: a backup scanner told users to rebuild from a note while the rebuild scanned only live files).
