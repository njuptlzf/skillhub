---
name: cbm-investigate
description: Orchestrate graph-backed direct bug fixing with blast-radius awareness. Use for a bug report that needs a read-only cause check before a fix, a structural analysis that surfaces a real bug to fix now, or a design discussion requiring code structure context. This is the gstack v1.98+ direct-fix flow, with no dependency on the retired /investigate skill.
---

# cbm-investigate — graph-backed direct fix with supplementary checkpoints

## Why there is no `investigate` dependency

gstack retired `/investigate` in **v1.98.0.0 (2026-11-07, GST-1717)**. A preregistered eval on 18 real bug-fix tasks (20 trials each) found `/investigate` passed 50.0% of trials versus 47.2% with no skill (+2.8 points, 95% CI -5.8 to +11.4), and a passing fix cost about **43% more** with the skill. `./setup` no longer installs it and removes existing gstack-owned copies. See the official changelog: https://github.com/garrytan/gstack/blob/main/CHANGELOG.md (section 1.98.0.0).

The replacement is **not another skill**. Bug reports now go straight to a fix through a lightweight direct flow:

1. **One read-only check of the cause.** No edits during this step.
2. **If the cause is still unclear:** write a focused test that fails on the bug, before any source edit.
3. **Root-cause fix, then rerun** that test and the relevant suite.

This skill keeps that flow and adds blast-radius awareness plus three supplementary checkpoints that prevent observed failure modes. All structural code queries are delegated to `codebase-impact-analysis`; this file never reimplements its tool mapping or traversal policy.

**Code query delegation:** Which MCP tools to use (`search_graph`, `get_code_snippet`, `trace_path`, `search_code`) and their applicable rules are fully defined by `codebase-impact-analysis`'s capability index and Anti-degradation rule. This skill does not duplicate a tool-mapping table. When both are active, codebase-impact-analysis's MCP specification governs all structural queries.

**Tool names are hints, not contracts.** Names here were verified against codebase-memory-mcp 0.12.1; the authoritative capability set is the live `tools/list`. If a named tool is absent, do not error and do not fall back to Grep — take the *capability* the step names and use whichever tool's description serves it, then say which substitution you made. Every "always"/"must" here binds the **step**, not the spelling of a tool.

**Cross-repo is not a graph traversal.** `search_graph` and `trace_path` are scoped to one indexed project; `cross-repo-intelligence` resolves service-boundary edges only (HTTP / async / gRPC / GraphQL / tRPC). A library-and-its-host pair measures zero regardless of coupling. Multi-repo chains are stitched from import statements with a locator on each side — see `codebase-impact-analysis` `references/workflows.md` Workflow 5. Never present a single-repo trace as a cross-repo conclusion, and never let a 0-edge cross-repo scan read as "these repos are unrelated".

**Cross-file-type search rule:** When searching for a configuration field name or value, cover all relevant file types — source, `.sql`, `.yaml`/`.json`, and any file with template syntax (`{{.}}`, `${…}`, Jinja). Searching only source files misses template-defined values. With `search_code`, do not pass a single-extension `file_pattern` as the sole filter for configuration identifiers — run at least one search with no file-type restriction.

The MCP gate (codebase-impact-analysis Step 0a) must pass before ANY code query in any entry point. This is why every entry point loads `codebase-impact-analysis` first.

Three entry points, chosen by what the user led with:

## Step 0 — Preflight: locate `codebase-impact-analysis`; load before queries

Before doing any real work:

1. **Locate `codebase-impact-analysis` only.** Confirm it is reachable in this session (host skill mechanism or file on disk). There is no second required skill and **no download fallback**: do not download, reconstruct, or simulate a retired `investigate` skill. If the host still exposes a locally installed `investigate` file, that is irrelevant to this workflow and must not be loaded for its process rules.
2. **Load its full content** before the first structural query. Once loaded for a run, it does not need reloading later.
3. **Freshness visibility belongs to Step 0.** Emit the freshness status table defined in `codebase-impact-analysis` Step 0b before the first `search_graph` / `trace_path` / `search_code`. This skill deliberately does not restate its format or the 0b / 0b-multi procedure — read them from that skill, not from memory.

Stop before any analysis if `codebase-impact-analysis` cannot be located, cannot be loaded, or its MCP gate does not pass. Say plainly what failed. Do not fall back to Grep/Read for in-scope targets.

## The direct-fix flow (gstack v1.98+)

Apply this in Entry A and, after a confirmed defect, in Entry B.

**Step F1 — One bounded read-only cause check (mandatory).** Use codebase-impact-analysis for exactly one bounded pass: symbol lookup plus inbound trace around the suspect. Run the **full Workflow 1** (depth widening, outbound trace, cross-service boundary) only when a risk signal in Entry A step 1 is present. Apply the supplementary checkpoints below only when their triggers fire. No source edits in this step. A small, well-understood bug may be fully explained here.

**Step F2 — Failing test if still unclear.** If F1 cannot establish the cause with a concrete `file:line` locator, write a focused test that reproduces the reported behavior and assert it fails before any source edit. Do not guess a fix to make the test pass — the test exists to pin the failure, not to be optimized away.

**Step F3 — Fix and rerun.** Apply the minimal root-cause fix, rerun the failing test, then run the relevant full suite. Code lookups during F3 still go through codebase-impact-analysis's MCP tools, not Grep/Read. Report the result as: cause with locator, failing test, fix, rerun outcome.

### Supplementary checkpoints inside F1

**1.1 Anti-anchoring with value lifecycle tracing — fires when about to blame one merge function, filter, or guard clause.** Ask: "Is the value already wrong BEFORE it reaches this point?" Answer all three:
- **定义 (Definition):** Where is the value produced? Search all file types (source, `.sql`, `.yaml`/`.json`, `{{.}}` / `${…}` templates — see Cross-file-type search rule). Is it a template variable, system parameter, default, or seed data? What does it resolve to in this scenario?
- **传递 (Transformation):** Every render/merge/override/filter step between definition and observation, with priority order — does a later step override an earlier one?
- **重新生成 (Re-generation):** Does a re-render step overwrite the user's saved value with a definition-time default?
- **Conclusion:** If the definition already produces the wrong value, or a re-generation step overrides it, the downstream suspect is not the root cause. Move upstream.

**1.5 Early impact gate — fires when about to dismiss a gap because a guard exists on one consumer path.** Run `trace_path(direction="inbound")` on the function whose output carries the gap, not on the upstream function, and verify EVERY consumer has the guard. If any lacks it, the gap is real. Cross-project chains require per-project index freshness checks (codebase-impact-analysis Step 0b-multi); stop at one project only if the chain truly ends there. See "Protection coverage verification" in codebase-impact-analysis `references/analysis-rules.md`.

**1.6 Handoff promise verification — fires when a state S tells the user or code to perform action A** (error message, warning modal, "run X to recover"). A call graph cannot connect a prose recommendation to its implementation:
- Run `trace_path(direction="outbound")` from BOTH the predicate that fires the message and the action it points to, down to data-access leaves, and diff the leaf sets. Same entity described differently must read the same pool; disjoint pools = broken contract.
- Check durability: do A's write leaves match the recovery path's read leaves? If the recovery scans only live objects while S has none, the fix evaporates on restart. State the doubt, do not assume it away.
- Write ONE seam test that constructs S then runs A end-to-end. Per-function happy-path tests do not catch this class (observed escape: a backup scanner told users to rebuild from a note while the rebuild scanned only live files).

## Entry A — symptom-driven (a bug report came first)

1. Load `codebase-impact-analysis`, emit the freshness table, and run **F1** (bounded: symbol lookup + inbound trace). Run the **full Workflow 1** only when at least one risk signal is present:
   - the fix would touch more than one file or cross a module/package boundary;
   - the caller set is unknown, or the graph shows a wide / cross-service fan-out;
   - the user explicitly asks for blast-radius or impact scope.
   For a single-file, locally understood fix with a confirmed cause, skip the full trace and go to the scope gate. "Nothing much to trace" is a result, not a reason to add ceremony. Depth, widening, and outbound direction still come from Workflow 1, not from this file.
2. Feed the blast-radius result into the fix gate: if the graph shows a wide or cross-service blast radius, or the fix would touch more than 5 files, surface it before editing and ask the user about scope. Do not make the user hear the same warning twice from two mechanisms.
3. Run **F2** only if F1 left the cause unclear; otherwise proceed directly to **F3**.
4. Run **F3**, then give the short report: cause + locator, test (if any), fix, rerun outcome.

## Entry B — structure-driven (impact analysis surfaces a real bug)

1. Load `codebase-impact-analysis` and run Workflow 1 or 3 per its own SKILL.md — including output discipline (`file:line` for every behavioral claim, findings merged into one current conclusion, implicit assumptions stated and verified) and the anti-degradation rule (MCP tools, not Grep/Read).
   - **Cross-project trigger:** if the failure consequence crosses a service boundary, verify index freshness for every relevant project and follow Workflow 5 for the hop — the graph stops at project boundaries; each side gets its own locator and the linkage is stated as stitched, not followed.
   - **Don't stop at the nearest consumer:** reach the end-user behavior layer or confirm a gate blocks propagation. See codebase-impact-analysis "Protection coverage verification" rule 5.
2. If the finding is a real defect (wrong branch logic, missing guard, documented failure mode with no handling), ask the user explicitly whether to fix it now. Do not silently patch mid-analysis.
3. If nothing actionable turned up, or the user says no: stop. The analysis is the complete answer. Do not manufacture a fix flow just because this skill exists.
4. If the user confirms: **skip F1** — the cause is already established from code structure. State it as `Root cause hypothesis: [defect, file:line]`, run the full Workflow 1 blast-radius trace only if a risk signal from Entry A step 1 applies and it has not already been run, apply the scope gate, then go straight to **F3** (F2 remains mandatory when no failing test exists for the fix).

## Entry C — design discussion (no bug, structural understanding only)

1. Load `codebase-impact-analysis` and run impact analysis — `search_graph` to locate symbols, `trace_path` to map call chains and blast radius. Scope is Workflow 3's inbound minimum; add outbound and widen when the design spans modules or state transitions. Verify per-project freshness for cross-service designs. Every behavioral claim gets a `file:line` locator and implicit assumptions are stated and verified.
   - **Anti-degradation:** while Entry C is active, structural queries about targets inside an indexed project must use codebase-impact-analysis's MCP tools. Targets outside every indexed project (dependency/module-cache source, unparsed file types, runtime probes) are legal file reads only after the scope test proves them outside, and must be labelled as file-read evidence, never graph-backed.
2. Present findings. This is analysis, not a fix plan.
3. **Default: no code modifications.** Do not invoke the fix flow unless the user explicitly asks.
4. Ask specifically whether to proceed with code changes:
   - Concrete change requested now → skip F1, go to the scope gate and **F3**.
   - Understanding only → stop.
   - More exploration → loop to step 1 with the new target.

## What this skill deliberately does not do

- No dependency on `investigate` or any gstack preamble/telemetry/freeze logic. If a local gstack install still has `/investigate`, this workflow does not load or follow it; the v1.98 direct-fix flow replaces it.
- No new risk-scoring, graph-query, tool-mapping, or depth/widening policy — `codebase-impact-analysis` owns all of that. This skill only adds the direct-fix sequence, the blast-radius gate, and checkpoints 1.1 / 1.5 / 1.6.
- No DEBUG REPORT shape or AskUserQuestion template of its own. Keep the final report short and evidence-led: cause + locator, test, fix, rerun.
- No merged voice. `codebase-impact-analysis` stays plain and structural; this skill has no voice of its own — it is routing plus checkpoints.

## Skip conditions

Most requests need `codebase-impact-analysis` alone. Reach for `cbm-investigate` only when the task genuinely needs a cause check plus blast-radius awareness before a fix: a bug report that may touch many callers, a structural pass that surfaces a real bug the user wants fixed now, or a design discussion that needs structural context before proposing changes. If unsure, use the single skill and pull this one in only when the other concern appears.

Entry B stops at the analysis result when there is no confirmed defect, and Entry C stops at analysis by default. Being inside `cbm-investigate` is not a reason to manufacture a fix — the orchestration exists to connect cause-checking and blast-radius analysis when both are needed.
