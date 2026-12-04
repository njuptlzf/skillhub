# Workflows

Pick the matching workflow after `setup-gate.md` passes. All workflows end with `persistence.md`.

**How to read the tool calls below.** Each step names the *capability* it needs and, in parentheses, the current implementation. Parameter names are indicative, not a signature — take the live schema from this session's `tools/list` before calling, and if a named tool is missing, substitute another tool serving the same capability (from SKILL.md's capability index) rather than skipping the step or reaching for Grep. What must not be substituted is the *step*: the order and the evidence it produces are the point.

## Workflow 1 — 改函数前评估影响 (pre-change impact analysis)

Goal: before touching a function, know exactly what breaks if its behavior/signature changes.

1. `search_graph(name_pattern=".*<func>.*", label="Function")` (or `Method`) to resolve the exact qualified name — don't assume the user's casual name matches the graph's. **Keep the `label` filter**: without it, documentation `Section` and `Route` nodes outrank real code (measured: a `.*Store.*` name search returned 5 of 5 hits as doc sections, hiding every actual store function).
2. `trace_path(function_name=<qualified_name>, direction="inbound", depth=3-5)` — this is the blast radius: every caller, transitively. **Read `callers_total` next to `callers`.** When they differ the page is short — re-call with `cursor=<next>` and every other argument unchanged, until `has_more: false`; or state the coverage as `N/M callers` and call it out. A truncated traversal is not a blast radius, and the default page is small enough to be reached in ordinary code.
3. `trace_path(direction="outbound")` too if the change might alter what the function calls.
4. If there are uncommitted local edits already, prefer `detect_changes` — it maps the actual git diff to affected symbols with risk classification.
5. Cross-service check: if the function backs an HTTP/gRPC/GraphQL route, use the boundary lens directly — `trace_path(mode="cross_service")` — rather than inferring boundaries from a call graph; `get_architecture(aspects=["routes"])` and `search_graph(label="Route")` are the supporting views. **Finding the edge is not the finish line.** Any claim about what happens on the far side must be backed by receiving-side code in the downstream project's index; if that project isn't indexed, flag the behavior as unverified.
5a. **CB-FE — direct caller layer, mandatory when the diff touches generated frontend code.** Generated-code paths are profile data.
   - For each changed API name, `search_code(pattern="<API name>", project="<frontend-project>")`.
   - Hits only under generated-code dirs → no direct frontend caller; go to `CB-ASYNC`.
   - Hits under UI code (paths from profile) → real caller; trace up and report with `file:line`.
   - Zero hits → go to `CB-ASYNC`.
   - Per changed API state exactly one verdict: `direct frontend caller: <component>@<file:line> — UI testing applicable`, `async-reachable: <flow> — UI testing applicable for <trigger scenario>`, or `neither — see CB-GATE negative confirmations; UI/E2E testing does not apply`. Do not collapse per-change-item verdicts into one per-PR statement.
5b. **CB-ASYNC — async-reachability layer, mandatory when a changed function is reachable without a direct synchronous caller.** Zero direct callers is the expected shape for staged-execution functions — never read it as "no impact".

   **Trigger condition — feature-driven, never path-based**, applied per changed function:

   - **S1** — signature accepts a staged-change message (deploy / migrate / upgrade / provision / stage / rollback / release types).
   - **S2** — reached through a streaming RPC (server/client/bidi stream instead of unary).
   - **S3** — workflow-engine activity/workflow (`Register*` / `Execute*`).
   - **S4** — invoked from inside an event / message-queue handler.
   - **S5** — reads/writes the persisted model an upgrader maintains, or is a method on a type whose `Upgrade*` / `Set*` / `extract*Version` members are invoked by the upgrader/migrator.

   Any ONE signal triggers the full procedure. Verdict is per change item.

   **Analysis procedure:**
   1. Start from the entry point the impact profile lists for this flow — stream handler, route handler, workflow entry, consumer callback. If none, discover it via `get_architecture`, `search_graph(label="Route")`, `search_code` for engine/bus registration. Do not infer from domain nouns.
   2. Confirm every repo on the chain is indexed (`setup-gate.md` 0b-multi).
   3. Trace the chain across projects: current repo `search_code` changed function → walk up to dispatching API endpoint → frontend project `search_code` endpoint / API-client name → consumer repo `search_code` handler.

      **Direction rule (mandatory):** start from the already-existing entry point and walk **down** to the changed function and **up** to the frontend trigger. Chain to verify: **frontend trigger → API client → API endpoint → entry handler → changed function**. `trace_path(inbound)` returning nothing on the changed function is expected, not grounds for "no UI impact".

      **MCP tool fallback (mandatory when a result looks silently wrong):** `search_code` may treat `|` literally and emit a `pattern contains '|' but regex=false` warning. If an alternation search returns 0 hits without an index-stale signal, fall back to `Bash` with `grep -rln "<pattern>" --include="*.go" <path>` to verify. Never conclude "no caller found" from one suspicious 0-hit result for a common identifier.
   3a. **Per-change-item verdict gate:** list EVERY modified function and assign one of:
      - `<func>@<file:line> — async-reachable: <hop-by-hop flow with locators>, UI testing applicable for <trigger scenario>`
      - `<func>@<file:line> — direct frontend caller: <component>@<file:line>, UI testing applicable`
      - `<func>@<file:line> — no direct caller AND not async-reachable. Negative confirmations: (a) no S1–S5 matches; (b) no route / stream handler / workflow registration / event consumer references it; (c) no staged-change message type in its signature. UI/E2E testing does not apply.`
   4. Identify UI test scenarios from the profile's flow vocabulary — do not invent flow lists.
   5. Document the flow hop-by-hop with `file:line` per hop and per repo.

   **`CB-GATE` — completion gate, mandatory per triggered function.** Answer all three before leaving CB-ASYNC; any "no"/"unsure"/missing locator means incomplete:

   1. **TRACE** — for every arrow, is there a `get_code_snippet` locator on the receiving side? Caller-side only → mark UNVERIFIED and drop the claimed downstream behavior.
   2. **ENTRY POINT** — did the trace start upstream and walk down? Starting from the changed function + empty inbound = invalid.
   3. **ASYNC CHAIN** — for every hop write `VERIFIED at <file:line>` or `UNVERIFIED — inferred from <source>`. Naming/directory/memory inference caps confidence.

6. Pull a couple of representative caller snippets with `get_code_snippet`.
7. **Phase 1 completion self-check (mandatory before report):**

   - [ ] Every modified file appears in at least one analysis path, OR is annotated "out of scope, no callers, reason: <...>".
   - [ ] Every "no direct caller AND not async-reachable" verdict has the three negative confirmations from CB-ASYNC 3a.
   - [ ] Every "UI testing applicable" verdict names a specific frontend trigger scenario with `file:line`.
   - [ ] Every conclusion has a written falsification mode and a "this failure mode does not apply because <...>" answer.

**Output**: short risk report — direct callers count, transitive depth, cross-service edges, plain-language risk verdict (low/medium/high) with reasoning. Offer `manage_adr` for breaking changes.

## Workflow 2 — 安全重命名 (safe rename)

Goal: zero missed references.

0. **Coverage preflight (one call, before trusting any zero result).** Ask the coverage capability (`check_index_coverage`, or `index_status(diagnostics="summary")`) whether the changed files' language is actually covered by the graph. A rename sweep whose graph half returns zero is only good news when coverage for that language is confirmed; an uncovered language turns "graph-confirmed: none" into a false negative that reads like a clean bill of health. State the coverage verdict in the output.
1. `search_graph` to resolve exact qualified name; watch for overloads/shadowed names, disambiguate with `file_pattern` or `label`.
2. `trace_path(direction="inbound", depth=5)` — every graph call site.
3. **Always also run `search_code`** for the old name as text — the graph can miss dynamic dispatch, reflection, config, docs, and languages outside the best LSP tiers. **Raise the limits first**: text search defaults to 10 symbol rows while `total_results` may be several times that, so pass an explicit `limit`/`result_limit` and compare `results_returned` against `total_results` / `total_grep_matches`. Paging to `has_more: false` is not optional here — an incomplete union is the exact failure a rename check exists to prevent.
4. Union both result sets. `search_code`-only hits are manual-review items — flag explicitly.
5. After the rename edit, re-index (or rely on watcher) and `search_graph` the old name — expect zero hits. Don't skip verification.

**Output**: call sites grouped as "graph-confirmed" vs "text-match only, needs manual check", plus post-rename verification result.

## Workflow 3 — 理解业务执行流程 (business flow tracing)

Goal: end-to-end narrative for someone who didn't write the code.

1. `get_architecture` first — **but name the aspects you need**. The default is a summary view: languages, packages, entry points and label/edge counts. It does **not** include routes, hotspots or clusters, so "get the architecture and read off the routes" silently yields nothing. Pass `aspects: ["routes", "hotspots", "clusters", "entry_points"]` explicitly, or `["all"]` when the question is broad.
1a. If the user points at a **file or module** rather than a function, take the file outline first (`get_file_outline`) to get its symbol skeleton, then decide which chain is worth tracing. Reading the whole file to find that out burns context and still leaves you guessing at the call graph.
2. If user names a feature rather than a function, use `search_graph` / `search_code` to locate the likely entry symbol.
3. `trace_path(direction="outbound", depth=3-5)` from entry point; narrow with `label`/`file_pattern` or walk in stages if too wide.
4. For cross-service flows, check `HTTP_CALLS`/`ASYNC_CALLS`/`EMITS`/`LISTENS_ON` edges with `query_graph`, e.g.:
   `MATCH (a:Function)-[:CALLS|HTTP_CALLS|ASYNC_CALLS*1..4]->(b) WHERE a.name = 'CreateOrder' RETURN b.name, labels(b)`
   Edge only proves a call happens — continue into downstream project code for any claim about downstream outcomes.
5. `get_code_snippet` for key hops (not every hop).
6. Louvain clusters from `get_architecture` help with "what module owns this" questions.

**Output**: narrative walkthrough (entry → key steps → side effects → where it ends), not raw node dump. Short Mermaid sketch optional.

## Workflow 4 — 改后残留核对 (post-change residual sweep)

Trigger: any change that **removes or renames** a symbol, constant, config key, folder, or user-facing identifier — not just formal renames.

1. Finish the code edit and typecheck first; sweep against the new state.
2. Re-index: `index_repository(mode="fast")` (or rely on watcher if `index_status` shows fresh).
3. For each retired name:
   - `search_graph(name_pattern=...)` → expect zero symbol nodes.
   - `search_code(pattern="<name>")` **without file-type restriction** → expect zero hits except explicitly admitted ones. Catches strings, configs, docs, comments.
4. Adjudicate every hit; only three exemptions, each named in the report:
   - change history (changelog, commit messages, ADR "we used to…")
   - intentional back-compat (migration/cleanup code — cite it)
   - not yet updated and being fixed right now — list as follow-up, never silently pass
5. Documentation is NOT exempt. A README line describing deleted behavior is a stale reference.

**Output**: one line per retired name — `residual sweep: <name> → clean` or `→ N hits: [adjudication per hit]`. Not run must be reported as `not run`, never omitted.

**A green test suite does not substitute for this step.** It says nothing about docs, config keys, or dynamic strings no test touches.

## Workflow 5 — 跨多仓链路 (cross-repo chain)

Trigger: the question spans two or more repos — a consumer and the package/service it depends on. The impact profile's ecosystem table (`setup-gate.md` §0d) names the candidates; without a profile, the workspace scan in §0b-multi finds them.

**Scope first: one run = one instance.** "Multi-repo" means **N projects indexed by the same cbm server**, each with its own project name and its own DB. The server boundary is a hard wall (`setup-gate.md` §0a-scene), not a repo boundary — one instance's projects are invisible to another and vice versa. Validate and report per instance; never splice a chain that spans two servers.

**Step 0 — decide membership before touching any repo.** Being co-located on disk, being indexed by the same cbm server, or having similar names does **not** make two repos one chain. A repo joins the analysis only if one of these holds:

- it is listed in the impact profile's ecosystem table (`setup-gate.md` §0d) — the default source of truth;
- or a concrete coupling is demonstrated with a locator on **both** sides (a route literal, a runtime module path, an embedded build artifact, a shared config key).

Everything else is **out of product**, and the correct output is to say so. A repo you merely happen to have indexed is not part of the answer.

**Proving absence is a valid deliverable.** "A and B are unrelated" needs two zero-result searches, one from each side, plus one line:

```
out of product: <repo-B> — search_graph("<repo-B's domain term>") in <repo-A> → 0;
                search_graph("<repo-A's domain term>") in <repo-B> → 0. No coupling.
```

Measured, not assumed — both directions returned 0. Without that line a reader cannot tell "checked and unrelated" from "never checked", and the second is the failure mode this skill exists to prevent.

**Never use `target_projects: ["*"]` to discover relationships.** A wildcard scan enumerates every project on the instance and will link anything that happens to share a name across products. Pass the explicit member list from the profile; if a new member is genuinely found mid-run, add it deliberately and say why.

**The premise that fails first: even on one server, the graph does not cross the project boundary.**

Measured on 0.12.1, one instance, one product, four repos, three in one delivery chain:

- `index_repository(mode="cross-repo-intelligence", target_projects=["*"])` scanned 4 projects in 3.6 s → **0 cross edges** (0 http, 0 async, 0 gRPC, 0 GraphQL, 0 tRPC).
- `query_graph` on the consumer project's 12 `HTTP_CALLS` edges: **all 12 terminate at local `__route__ANY__…` stub nodes** inside the same project. An HTTP edge records "something reaches this path"; it never lands on the callee repo's `Route` node.
- `search_graph` for the dependency's package name in the consumer → **0 results**; for the shared port name in the producer → **0 results** as well.
- What did link them: `search_code(pattern="<package name>", mode="files")` in the consumer → 6 files, 43 results.

`cross-repo-intelligence` therefore resolves **service-boundary edges between projects that declare deployable services** (HTTP / async / gRPC / GraphQL / tRPC), and two library-style repos will always measure 0. That 0 says nothing about whether they are related.

**Where the chain actually breaks: runtime module resolution.** The consumer's trace ends at a loader, not at a boundary:

```
createProductSession  (30 callees)
  └─ loadMemoryProviderModule
       const mod = await import(pathToFileURL(resolved).href)   ← path computed at runtime
```

The graph has the edge into `loadMemoryProviderModule` and stops there, because the callee is a **string**. The same shape covers the other common seams: `require(expr)`, plugin/extension registries, DI containers, `register*` factories, `eval`-style dispatch. A static call graph cannot cross a string, no matter how many repos are indexed.

**The second seam shape: a URL in a string.** A frontend→backend hop is usually a browser navigation, which is not an edge of any kind — measured across two repos of one product:

```
<consumer repo>  src/…/EnvActions.<ext>:88
          window.open(`${origin}/api/download/<artifact>?id=…`, '_blank')
<producer repo>  internal/…/server.<ext>:294
          s.Mount("/api/download/<artifact>", auth.ThenFunc(handler.Export<Artifact>))
```

No `HTTP_CALLS`, no `CALLS` — the link is a path literal on one side and a `Mount` string on the other. Stitch it by the literal: `search_code("/api/download/kubeconfig")` in both repos, then `trace_path` from the handler on the producer side.

**Hazard: duplicate code across repos produces false callers.** A repo that embeds another repo's build output indexes that output as its own modules — measured in one product: the backend repo carried a bundled copy of the frontend's `src/apps/...` tree under its `…/server/web/static/js/` path. A "consumer" found there is a frozen snapshot, not live source. Before citing a cross-repo hit, check whether the path is a build artifact (`static/`, `dist/`, `vendor/`, hashed filenames) and prefer the repo that owns the source.

**The procedure:**

1. **Per repo, per gate.** Run `setup-gate.md` §0b separately for every project on the chain, one at a time, each with its own row in the freshness table. A chain is only as fresh as its least-fresh hop.
2. **Read `index_status.cross_repo` before any boundary claim.** `{status: "never_run"}` means cross-repo linking was never attempted — "nothing else depends on this" is then unsupported, not confirmed. `{status: "ran", total_cross_edges: 0}` is a real measurement: no *service* edge, and still no evidence of absence for library coupling.
   **Cost, and do not run it as a reflex:** it is a blocking build whose price scales with graph size — 4.1 k-node project → 3.6 s, 62 k-node project → **328 s**. `async: true` is refused for this mode, so it can outlive a client's call deadline. Run it deliberately, once, when a boundary question actually turns on it.
3. **Find the loader seam, not the package.** In the consumer repo, trace the relevant entry outbound until it reaches a function that resolves a module at runtime (`load*Module`, `import(`, `require(`, registry lookup). `search_code` on the package name (`mode: "files"`) confirms where the package is referenced; the loader tells you *which* export is taken from it.
4. **Resolve each side separately.** In the producer repo, `search_graph` the exported symbol the loader picks up, then `trace_path` from there. Two independent traces, never one continuous one.
5. **Stitch at the loader, and say so.** The report names the seam: "no graph edge connects these — `loadMemoryProviderModule` imports `<resolved path>` at runtime (`file:line`), and its `default` export is `<producer qn>` (`file:line`)". A cross-repo claim with a locator on only one side is a fabricated graph claim and reads exactly like a real one.
6. **Contract drift is a result, not noise.** If the profile's vocabulary names a symbol and the producer repo cannot resolve it, that is neither "no such capability" nor a licence to go grep-only: it means the profile mapping is stale (§0d) or the implementation is structural (duck-typed, no shared identifier). Say which, and list the searches that support it.

**Failure mode this prevents:** analysing one repo, finding plausible callers there, and presenting the result as a product-wide conclusion while the other projects on the instance were never queried — or worse, claiming a cross-project call edge that the graph cannot represent.
