---
name: codebase-impact-analysis
description: Pre-change impact analysis, safe symbol renaming, and execution-flow tracing on any indexed codebase, powered by a codebase-memory (cbm) knowledge-graph MCP server. Trigger on "改这个函数影响哪些地方", "谁在调用它", "重命名会不会漏改", "风险大不大", "理清这段业务/调用链", "这个函数是死代码吗", "画一下调用图" — and on follow-ups that continue such a thread ("那这个函数呢", "再往上追一层", "顺便看看谁调用它", "还有别的调用方吗") even when no server or skill is named. Also triggers as a GitNexus replacement for blast-radius / call-graph work, and whenever the task needs structural awareness of a real codebase rather than a single file. Keeps a per-product impact profile, so repeated analyses get cheaper instead of starting from zero.
---

# Codebase Impact Analysis (codebase-memory-mcp)

Uses the `codebase-memory-mcp` MCP server's persistent knowledge graph (functions, classes, calls, imports, HTTP routes) to answer three kinds of questions without grepping the whole repo:

1. **改前评估影响** — before editing a function, find everything that calls it (or is called by it) and classify risk.
2. **安全重命名** — before renaming a symbol, find *every* reference (graph + text) so nothing is missed.
3. **理解业务执行流程** — trace how execution flows from an entry point (route handler, CLI command, cron job) through the call graph.

This replaces GitNexus-style workflows. Where a habit from GitNexus was `detect_changes` / blast-radius / call-graph, use the cbm tools below instead — they cover the same ground with a persistent, auto-syncing local graph.

**Business-agnostic by design.** This file carries method only — no repo names, entry points, event buses or domain vocabulary. Every project-specific fact lives in that project's **impact profile** (Step 0d in `references/setup-gate.md`; template: `references/impact-profile-template.md`). When a judgement needs project data the profile does not have, discover it from code and offer to write it back — never add it here. That separation is what lets one copy serve every project and every agent harness.

## Capability index — which family of tools serves which intent

`verified: 0.12.1` (the upstream version *this hint column was last checked against* — not a version of this skill; see rule 3) · This is a **capability index, not a tool catalogue**. The tool set, parameter schemas and return shapes are already in this session's context via `tools/list`; that list is authoritative. This table only answers "which family of tools does this intent belong to", which no individual tool description can tell you because each one only knows itself.

| Intent | Capability | Tools (hint, not contract) |
|---|---|---|
| Locate a symbol's exact qualified name | Symbol lookup | `search_graph`, `get_graph_schema` |
| Who calls it / what it calls | Call-graph traversal | `trace_path` |
| How a value moves / how services and deployments chain | Path & topology traversal | `trace_path` |
| Read one function's or container's source | Source extraction | `get_code_snippet` |
| Get the shape of a project (entry points, routes, clusters) | Architecture overview | `get_architecture`, `get_file_outline`, `compare_graphs` |
| Text-level reference sweep (dynamic dispatch, config, docs) | Graph-augmented search | `search_code` |
| Anything the above cannot express | Custom graph query | `query_graph` |
| Index lifecycle: build / status / delete / project list | Index management | `index_repository`, `index_status`, `list_projects`, `delete_project` |
| Link two repos in one delivery chain, and prove the link | Cross-repo chain | `search_code`, `search_graph`, `index_status`, `index_repository` |
| Is the graph trustworthy for this code? | Coverage audit | `check_index_coverage`, `index_status` |
| Map an uncommitted diff to affected symbols | Change mapping | `detect_changes` |
| Persist a decision / feed runtime proof | Record & validate | `manage_adr`, `ingest_traces` |

The tools column names only tools on purpose — qualifiers belong here, where they cannot be mistaken for tool names:

- **Traversal depth** defaults to 3; the ceiling is 15, not 5. Widening past 5 is legitimate when fan-out is real.
- **Traversal lenses** (`mode`): `calls` (default), `data_flow` (filter by `parameter_name`), `cross_service`, `topology`, `deploy`, `run`. Same tool, different question — see the note below.
- **Architecture views** (`aspects`): the default is a summary — languages, packages, entry points, label/edge counts. `routes`, `hotspots`, `clusters`, `cycles`, `boundaries`, `file_tree` must be requested explicitly.
- **Per-file outline** is served both by `get_file_outline` (from a path) and by `get_code_snippet(source_mode="outline")` (from a symbol); `auto` switches to outline for containers past ~200 lines. `compare_graphs` diffs two index states of a project.
- **Cross-repo linking is a build mode, not a query.** `index_repository(mode="cross-repo-intelligence", target_projects=["*"])` resolves service-boundary edges (HTTP / async / gRPC / GraphQL / tRPC) between the projects **of that one instance**; `index_status.cross_repo` reports whether it has ever run and how many edges it found. It does **not** link runtime module loading — see the multi-repo rule below.

Three rules that decide what this table costs you:

1. **A name in this table is a hint, not a contract.** If a named tool is absent from `tools/list`, do not error and do not fall back to Grep — pick another tool whose description matches the *Capability* column, and say which substitution you made. A tool present in `tools/list` but absent from this table is fully usable; judge it by its own description.
2. **Do not "fix" this table by adding a row per new tool.** A new tool belongs here only if it serves an intent that no row covers. Otherwise it is one more implementation of an existing row — that is what the *hint* column is for. Tool count has gone 8 → 17 without the intent list changing; intents are the stable axis, tools are not.
3. **Maintenance cost, stated plainly — this is what the two rules above buy you.** Adding a tool upstream defaults to **zero edits here**: it is usable immediately from its own description, it is just not yet *preferred* for any intent. A tool that disappears or is renamed also costs zero edits — rule 1 converts the dead hint into a capability match instead of a failed call, and `scripts/check_tool_drift.py` reports the stale hint so you can refresh it whenever you are next in the file. What this does **not** promise: that a newly added tool is automatically the first choice for its intent. Ranking is a human judgement ("`compare_graphs` is now the right answer for X"), and that is the one edit no abstraction can remove. Listing exists for **ranking**, not for version-proofing — version-proofing is rules 1 and 3.

**The traversal tool is five lenses wearing one name.** `calls` answers "who calls whom". `data_flow` answers "which argument of which caller reaches which callee" — that is what the protection-coverage and handoff-promise rules actually need, and no amount of `calls` depth substitutes for it. `cross_service` / `topology` / `deploy` / `run` answer boundary, infrastructure and deployment questions a pure call graph cannot express. Picking the lens is part of choosing the capability, not an afterthought — and a lens that returns zero is evidence about the lens, not about the code.

Qualified names look like `<project>.<path_parts>.<name>` — always get them from a lookup tool's output rather than guessing.

Drift is checked mechanically, not from memory: `scripts/check_tool_drift.py` compares this table against a live `tools/list` dump and prints names that are expected-but-missing and present-but-unlisted.

## Reference routing (read on demand, all one level deep)

| File | Read when | Mandatory? |
|---|---|---|
| `references/setup-gate.md` | **Every run, before the first MCP query** — MCP entry-point discovery, HEAD-based freshness check, multi-project scan, cross-branch worktree, impact-profile discovery, profile privacy policy (§0d-privacy); also **the no-baseline fallback** — `indexed_checkout_sha: null` / `freshness.verdict:"unknown"` with a valid `head_sha` means the HEAD comparison proves nothing, so drop to the mtime sentinel and do **not** rebuild to obtain a SHA | Yes |
| `references/tool-resolution.md` | When a tool is not directly callable, ToolSearch returns nothing, or the entry point is unclear — deferred tool vs outage | On any resolution failure |
| `references/analysis-rules.md` | Before any structural query or report — MCP-over-grep rule, cross-skill override, locator discipline, protection coverage, handoff promise verification. **Also mandatory before answering any documentation/prose question** — a status header, a `待办/待实施/已实施` word, a README table, a comment, a config value: §Stale-index targets rule 3 routes those to `Read` on disk first, with the graph used only to locate | Yes |
| `references/workflows.md` | After gates pass — Workflow 1 impact / 2 rename / 3 flow trace / 4 residual sweep | Pick one |
| `references/persistence.md` | Before the final report — profile state line, opt-in write-back gate + memory rules | Yes |
| `references/operational-notes.md` | Cross-repo work, unexpected query results, capability gotchas | As needed |
| `references/impact-profile-template.md` | When creating a new impact profile | On first contact |
| `scripts/check_tool_drift.py` | After any cbm upgrade, or when a hinted tool name fails | On upgrade |

## Non-negotiables (details live in the references)

- **Route by scene before resolving the entry point**: WSL workspace → the instance mounted for WSL; Windows workspace → the instance mounted for Windows. Names are whatever your harness gave them — resolve by argument shape (§0a), never by a remembered name. See `references/setup-gate.md` §0a-scene. Never mix instances within one run.
- **First MCP call must be a real cbm call** (`list_projects` is natural). Never hardcode a server/tool name — resolve the entry point by argument shape (proxy / direct / CLI). Tool names are hints: if the name you expected is gone, match on the argument vocabulary instead. Never silently fall back to grep.
- **A failed call has three distinct causes — do not collapse them into "MCP unavailable".** `50001` / `not found` / `unknown server` = wrong entry point, retry with another shape. `active account daemon uses a different cache directory` = a competing cbm session holds the account lock, and the index you want is still intact on disk — this is a **configuration conflict, not an outage**; see `setup-gate.md` §0a-lock. Only a timeout / refused connection / empty mounted tool list is a genuine connectivity failure, and only that one stops the run.
- **Freshness is HEAD-based**: `index_status` → confirm `ready` → *then* `git rev-parse HEAD` → compare to `git.head_sha`. Never derive the verdict from `list_projects`'s SHA; never run the two checks in one parallel block. Repeat per project when the analysis spans repos. **`watch.watched: false` is normal, not a warning**: only the session's own project is auto-watched, so every other project's index is frozen until someone rebuilds it. Treat "no watcher" as "HEAD comparison is the only freshness signal", never as "it is probably fine".
- **Before a repo's first index: `.cbmignore` first, then ask the mode.** `.cbmignore` catches exactly what `.gitignore` misses — untracked scratch trees, agent/editor state dirs, generated code; one repo's graph was **63% a temp copy of third-party source** until this gate existed, which made a later run state the wrong thing about what that repo *is*. Then put the `full` / `moderate` / `fast` trade-off to the user instead of choosing: `moderate` removed 58% of one frontend repo's nodes, and a filtered file is a missed call site. Use **one** mode for the whole project family — cbm has no per-repo mode setting (`config get index_mode` errors; `index_mode` is only a record of the last build), so a mixed setup survives only as long as someone remembers passing different arguments. Details: `setup-gate.md` §0b 4a–4c.
- **Read the truncation signal before drawing a conclusion.** Results are paged, and the defaults are small. Traversal reports `callers_total` beside `callers`; search reports `total_results` / `total_grep_matches` beside `results_returned`; both carry `truncated`, `has_more` and a `next` cursor. "Blast radius: 5 callers" is simply wrong when `callers_total: 14`. Either page until `has_more: false`, or state coverage explicitly as `N/M rows` in the report. A rename union or a residual sweep assembled from a truncated `search_code` is the silent-incompleteness failure this skill exists to prevent — and default `limit` for text search is exactly where it hides.
- **`callers_total: 0` is not dead code — check interface dispatch first.** A method called only through an interface-typed receiver (`deps.ledger.settle(...)` where `ledger: Ledger`) has **no CALLS edge**; the graph records a module/type reference instead, so default `calls` mode returns 0 callers and opening `edge_types: ["CALLS","CALL_REFERENCE","USAGE"]` returns one module-level row. Before claiming "dead code", "lost edge", or "index regression", re-run with the wider `edge_types` and apply a **differential control** (a sibling method on the same interface must show the same 0-callers + module-edge shape). Measured on this product: `settle`/`reserve`/`release`/`finish` all read 0 callers while grep proved each is called. Details: `references/analysis-rules.md` §Interface-typed member calls.
- **An empty project list is not proof that a repo is unindexed.** An instance bound to a different cache directory answers `{"projects":[],"total":0}` or `project not found or not indexed` while the graph sits intact on disk under another dir — and its hint invites you to `index_repository`, which would rebuild a large index into the wrong place. Before any rebuild triggered by "not found", cross-check whether the same repo has nodes in another cbm instance (`setup-gate.md` §0a-lock, empty-list branch).
- **Two mandatory report lines are a precondition, not a courtesy.** Put both on the page **before the first *structural* query** (`search_graph`, `trace_path`, `search_code`, `get_code_snippet`) — not merely before the first finding: the freshness status table (`project | working-tree HEAD | index head_sha | status | verdict`) and the profile state line (`profile: found @ <path> — unchanged/updated` / `profile: absent — write-back skipped (no durable topology need)` / `profile: stale — <what>`). Stating state is mandatory; writing a profile is not. **Why a hard gate instead of a reminder:** the Step 0a giveaway check only catches the run where no cbm tool ran at all; it cannot catch the insidious variant — the gate passed, the graph was queried, and then Grep/Read silently became the evidence (`references/analysis-rules.md` §Stale-index targets, whose opening paragraph exists for exactly this). Lines written *before* the first query are the one artefact that distinguishes a honoured gate from one reconstructed after the conclusion.
- **Membership before linkage — co-location is not coupling.** A repo belongs in a multi-repo analysis only if the impact profile lists it, or a coupling is demonstrated with locators on both sides. Same parent directory, same cbm server, similar names: none of these qualify. A non-member gets one line — `out of product: <repo>` — with the two zero-result searches that prove it, never a placeholder in the chain. Details: `references/workflows.md` Workflow 5 Step 0.
- **Multi-repo means N projects on ONE instance, and the graph stops at the project boundary.** Each cbm server indexes its repos as separate DBs — a chain never spans two servers (one instance's projects are invisible to another), and even on one server `cross-repo-intelligence` links declared *service* edges only: an `HTTP_CALLS` edge terminates at a local `__route__ANY__` stub, never at the callee project's route node. Where two repos meet through **runtime module resolution** (`await import(path)`, `require(expr)`, plugin registries), there is no edge to follow at all — the trace ends at the loader. So every hop gets its own locator on its own side, and the report says explicitly that the hop was stitched at the loader, not followed by the graph. Procedure: `references/workflows.md` Workflow 5.
- **MCP tools are primary for structural queries — for targets that are in the index.** `search_graph` not Grep for definitions, `trace_path` not Grep for callers, `get_code_snippet` not Read for function source, `search_code` not plain Grep for references. Targets **outside** every indexed project (dependency/module-cache source, file types the graph does not parse, runtime probes) are legal to read directly — but only after the scope test proves they are outside, and each such read must be declared and labelled as file-read evidence, never presented as graph-backed. Details: `references/analysis-rules.md` §Out-of-index targets. Runtime-value debugging is a per-query exception, never a session-wide downgrade.
- **Every behavioral claim gets a `file:line` locator**, including claims about the far side of a service boundary — an `HTTP_CALLS` edge proves a call, not the receiver's behavior.
- **No project facts in this file.** Repos, entry points, dispatch mechanisms, generated-code dirs, domain terms and known escapes belong in the impact profile. A first-contact multi-repo run must write the profile before reporting.
- **The impact profile is private local knowledge and must never reach a public repo.** It by design contains machine paths, repo layouts and user identity — exactly what must not leak. Before writing it, verify the target path is gitignored (`git check-ignore -v <path>`); preferred home is a git-ignored local dir (e.g. `.workbuddy/impact-profile.md`). Sanitize before any write into a tracked location: repo names relative to the common parent, no absolute paths, no usernames, no real vault names. Details: `setup-gate.md` §0d-privacy.
- **Persistence gate always runs** (`references/persistence.md`): report profile state, write back only when the opt-in criteria are met, and put verified volatile conclusions in memory. A one-off analysis with no profile is still a valid run.

## Quick workflow selection

| User asks | Workflow |
|---|---|
| "改这个函数影响哪些地方" / "风险大不大" / uncommitted diff | Workflow 1 (includes `CB-FE` / `CB-ASYNC` cross-boundary gates) |
| "重命名 X 会不会漏改" / "这个符号是死代码吗" | Workflow 2 (+ Workflow 4 after the edit) |
| "理清这段业务流程" / "请求从哪来到哪去" | Workflow 3 |
| "删掉/改名后还有残留吗" | Workflow 4 |
| 改动跨两个仓 / "这个改动下游产品会不会受影响" | Workflow 5 (cross-repo chain — the graph does not cross package boundaries) |

**Output**: a short, plain-language report — callers, risk verdict, or flow narrative — with inline locators, the freshness table, the profile state line, and any `PROFILE-UPDATE` / `MEMORY-TO-STORE` blocks required by `references/persistence.md`. Never a raw tool dump.
