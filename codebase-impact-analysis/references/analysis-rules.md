# Analysis rules (apply throughout, override co-active skills)

## Anti-degradation rule

**前置要求：** 任何代码查询之前，必须先确保本技能的规则已被显式载入当前上下文（通过该 agent 的 skill 机制加载，或直接阅读本文件）。不要在未加载技能的情况下直接用 Grep/Read 查代码——技能加载是 MCP 门控和以下 anti-degradation 规则生效的前提。跳过技能加载直接用 grep 全文搜索，会产出看起来有图谱背书但实际没有任何图谱保证的结果。

**跨 skill 生效声明：** 当本技能与其他 skill（如 `investigate`、`cbm-investigate`）同时激活时，本规则的 MCP 工具规范**覆盖**其他 skill 默认的 Grep/Read 代码搜索指引。即：其他 skill 中关于"用 Grep 查找""用 Read 读源码"的默认指令，在本技能已加载且 MCP gate 已通过的前提下，一律以本规则中的 MCP 工具替代为准。

After the Step 0a gate passes, MCP tools must remain the primary instrument for all structural code queries. Generic tools (Grep, Read, SearchCodebase, Glob) are supplementary, not substitutive:

- Finding a function/method/class definition → `search_graph`, NOT `Grep`
- Reading a function's source code → `get_code_snippet`, NOT `Read`
- Finding callers/callees → `trace_path`, NOT `Grep` for function name
- Finding files referencing a symbol → `search_code` (graph-augmented), NOT plain `Grep`
- Finding a function by business concept → `search_graph` with name pattern, NOT `SearchCodebase`

### Out-of-index targets — a scope test, not an exemption

The rules above govern queries **about targets inside an indexed project**. Not every target is one. A dependency's source in a package/module cache, a template the graph does not parse, a binary's runtime output — those have no nodes and no edges, so "use the graph" is not a stricter instruction there, it is an unexecutable one. **A rule set with no legal exit produces either a stall or a silent violation, and the silent violation is what actually happens** — the agent reaches for the tool it has wired up, and the output still reads as if the analysis were graph-backed.

So the boundary is checked, declared, and labelled. In that order.

**Scope test — run this before any Read/Grep the rules above would otherwise forbid:**

1. **Is the target under a project root that `list_projects` reports?** If yes, it is in scope — use the graph tool and stop here.
2. **Outside every indexed root?** Confirm, don't assume: one cheap query — `search_code(pattern="<a distinctive token from the file>")`, or `search_graph(file_pattern="<path fragment>")`. Zero hits proves it is out of scope.
3. **Inside a root but with no node** (parse gap: templates, data files, unsupported language)? The same query proves that too.

Only after step 2 or 3 may you read the file directly — and then file reading is **correct tool use, not degradation**. What it is *not* is graph-backed evidence, so the output must say which it is.

**Declare every out-of-index read, in the report, on its own line:**

```
out-of-index read: <path>:<line> — <external dependency | unparsed file type | runtime probe>
```

**Keep the three evidence classes separate; never let one launder another:**

| class | obtained by | what it actually proves |
|---|---|---|
| graph-backed | `search_graph` / `trace_path` / `get_code_snippet` | structure — definitions, call edges, blast radius |
| file-read | Read / Grep, declared as above | what the text says — no call-graph guarantee |
| runtime-observed | executing a binary, minimal repro | what happens at run time — no static guarantee |

A claim that mixes them without labelling is precisely the failure this file exists to prevent: the reader cannot tell a node-counted caller list from a grep hit list.

**Partial coverage is a stitch, not a gap.** When a trace stops because the callee lives in an external dependency, that is the same boundary as `workflows.md` Workflow 5: cite the last indexed hop, then the dependency source location, and say the hop was stitched. Never quietly drop the downstream half because the graph ran out.

For an **in-scope** target, nothing changes: if you reach for Grep to find "where is X defined" or "who calls Y" — stop, that is `search_graph` or `trace_path`. If you reach for Read to pull a function's source — stop, that is `get_code_snippet`.

**Runtime-value questions are a declared boundary, not an exemption.** The graph models structure (calls, imports, routes), not value flow: who aliases a buffer, whether two references share one `Uint8Array`, whether a mutation corrupts an object another holder still uses. Questions like "why does decrypting after re-encrypt fail when dek/kid/salt all match" cannot be answered by any graph query and belong to minimal-repro experiments. It is legitimate to use Grep/Read *to build those experiments*. What is NOT legitimate is letting one such question downgrade the whole session's code queries to Grep: "who still references the symbol I deleted" is a static-reference question and remains `search_code`'s job, in every session, even one that also contains runtime-value debugging. Judge the exemption per query, never per round.

The Step 0a "giveaway" check catches "zero MCP tools ran at all." This rule catches the more insidious case: the gate passed, then Grep/Read silently took over the actual analysis — producing output that looks graph-backed but has no graph guarantees behind it.

## Output discipline (all workflows, including follow-ups)

These rules apply regardless of which workflow triggered the analysis, and apply just as much to a follow-up question in the same thread as to the initial answer:

1. **Every behavioral claim needs a locator.** Any statement about what the code *does* — an error path, a side effect, a trigger condition, a "why" pulled from a comment — must be traceable to `file:line` or a qualified name the user could paste into `get_code_snippet` themselves. Put the locator inline the first time. **This includes claims about the far side of a service boundary.** A cross-service edge (`HTTP_CALLS`, `ASYNC_CALLS`) only proves a call crosses the boundary — it is not a valid locator for a claim about what happens downstream. Trace into the downstream project and cite the actual handling code there; if the downstream project isn't indexed, flag the behavior as unverified rather than inferring it.
2. **Follow-up findings get merged into one current conclusion, not appended as a footnote.** When a follow-up turns up something that changes or completes the picture, restate the conclusion as a whole. If new information changes a risk verdict, blast-radius count, or "who's responsible for X" statement made earlier, say so explicitly and give the corrected version.
3. **Implicit assumptions must be explicitly stated and verified.** State the assumption as a hypothesis, decompose it into verifiable sub-questions, and answer each by tracing actual code — not inference, memory, or plausible-sounding reasoning. If it cannot be verified by code, flag the conclusion as unverified.

## Protection coverage verification (cross-cutting)

When investigating whether a vulnerability or gap is mitigated by a protection layer (e.g., diff filtering, input validation, guard clause), do not generalize from one consumer path.

1. **Identify the function whose OUTPUT carries the gap** — not the upstream function that produces the input. Tracing the wrong function mixes protected and unprotected paths together.
2. Run `trace_path(direction="inbound")` on THAT function — this gives every consumer path.
3. For each consumer, check whether it has the same protection layer. Don't stop after confirming the first consumer.
4. If any consumer lacks the protection, the gap is NOT covered. Report it explicitly.
5. **Trace the complete consumer chain from failure point to end-user behavior.** failure point → status field update → frontend UI gate → API gate → downstream consumer trigger condition. The analysis is only complete when it reaches the end-user behavior layer or confirms a gate blocks propagation. This especially applies across multiple projects — each project's index freshness must be verified separately (see `setup-gate.md`).

**Failure mode this prevents:** finding a guard on the first consumer, declaring "the gap is covered," and never discovering a second consumer path with no guard. Also: stopping at "the consumer reports an error" without tracing whether the triggering flow is reachable at all.

## Handoff promise verification (cross-cutting)

The mirror of protection coverage. Protection coverage asks: a guard exists → does every consumer path have it? This asks: **state S recommends/commands action A (via a message, modal, notice, settings hint, or returned error text) → does A actually succeed while S holds?** The link from S to A is often a sentence of prose plus a user click, not a call edge — the graph is structurally complete and the design is still broken. When an analysis or fix touches guidance, run these mechanically:

1. **Name the pair.** Identify the predicate that emits the promise (function P, state S) and the action it points at (function A). Both must be concrete symbols with locators; "the user will click recovery" is not an analysis.
2. **Dual outbound trace.** `trace_path(direction="outbound", depth=3-5)` from BOTH P and A down to data-access leaves (store/vault/file/DB reads, collection producers). Structural edges are cheap here and this is where `outbound` earns its keep — inbound traces cannot see this defect class at all.
3. **Diff the pools.** List each side's leaf data sources. When P and A speak about the same entity in different words ("your encrypted notes" vs `vault.getFiles()`), verify the leaves read the same pool. Disjoint pools in a promise pair = dead loop, report it with both leaf locators, even though every call edge is present and correct.
4. **Durability follow-up.** If A mutates state that P later re-reads (P = "not configured", A = "configure/rebuild"), trace A's write leaves against P's read leaves: does what A persists land where P will find it after a restart? A success path whose result lives only in memory is a second, quieter instance of the same defect class.
5. **Seam test requirement.** The verification is not complete without a test that constructs S and runs A end-to-end asserting success (fails before the fix, passes after). Per-function happy-path tests on P and A individually are exactly what let the defect survive review.

**Failure mode this prevents:** a detection path and its recommended recovery scanning different data stores — the warning fires forever, the recovery answers "nothing found" forever, and each function's own tests pass because no test walks the handoff. Observed in the wild (sealed-note plugin, guard said "rebuild from your encrypted backups", rebuild scanned only live notes).
