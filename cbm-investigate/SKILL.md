---
name: cbm-investigate
description: Thin router for graph-backed direct bug fixing with blast-radius awareness. Use when a bug report needs a read-only cause check before a fix, an impact analysis surfaces a real defect to fix now, or a design discussion needs structural context before proposing changes. No dependency on the retired gstack /investigate skill.
---

# cbm-investigate — thin direct-fix router

gstack retired `/investigate` in v1.98.0.0 (GST-1717): +2.8pp pass rate (95% CI -5.8 to +11.4), ~43% higher cost per passing fix. The replacement is not a new skill — it is one read-only cause check, a failing test if still unclear, then the root-cause fix and a rerun. Source: https://github.com/garrytan/gstack/blob/main/CHANGELOG.md (1.98.0.0).

This file is a **resolver**: small enough to load every time, with deep rules routed on demand.

## Step 0 — preflight

1. Locate and load `codebase-impact-analysis` only. No download or reconstruction of `investigate`. If it cannot be located or loaded, stop.
2. **Resolve the cbm MCP entry point before any structural query.** Deferred tools are not unavailable tools: a failed direct call or a generic ToolSearch miss is not evidence of an outage. Follow `codebase-impact-analysis` `references/tool-resolution.md` — load exact schemas via ToolSearch, then make a real cbm call first (`list_projects` / `index_status`); only timeout, refused connection, or an empty mounted list after resolution is an outage. A lock/config conflict is not. **Gate: no graph-backed claim until a real cbm call succeeds.** Never degrade to Grep/Read for in-scope targets before this gate passes; if it truly fails, state which step failed and stop.
3. Emit **both** report lines before any finding: the freshness table (`project | working-tree HEAD | index head_sha | status | verdict`) and the profile state line from `codebase-impact-analysis`. `profile: found @ <path>` is allowed **only after actually opening and reading the file** — never echo a path from injected context. If you write back, read the file back and assert the exact new rows are present; a non-throwing `str.replace` or a changed mtime is not proof of write. Otherwise state `profile: absent — write-back skipped`. An omitted state line is a failure, not a style issue.
4. **Read coverage signals before concluding.** Graph results carry `callers_total` / `total_results` beside returned rows. Read them and report coverage as N/M when truncated; never infer completeness from the rows that happened to be returned. A grep hit list is not a caller count.

## Flow — F1 → F2 → F3

- **F1 — one bounded read-only cause check.** Symbol lookup + inbound trace around the suspect; no source edits. Run the full Workflow 1 (depth widening, outbound trace, cross-service boundary) only on a risk signal: multi-file / module boundary, unknown or wide caller set, or an explicit request for impact scope.
- **F2 — failing test if still unclear.** If F1 yields no cause with a `file:line` locator, write a focused test that reproduces the bug and confirm it fails before any source edit.
- **F3 — fix and rerun.** Minimal root-cause fix, rerun the failing test, then the relevant suite. Report: cause + locator, test, fix, rerun outcome.

## Scope gate

Before F3, if the graph shows a wide or cross-service blast radius, or the fix would touch more than 5 files, surface it and ask about scope.

## Entry selection

- **Documentation / status question** (which to-do is still undecided, what a design record says now, is this feature actually done) → **not a code question: do not open with the graph.** `Read` the authoritative doc first (`docs/fork/TASKS.md` here); the graph only locates the file. Quoting a graph snippet as present text is the failure this branch prevents — evidence rules: `codebase-impact-analysis` → `references/analysis-rules.md` §Stale-index targets rule 3.
- **Bug report** → F1 → F2 if needed → F3.
- **Impact analysis finds a real defect** → ask the user; if confirmed, skip F1, apply the scope gate, go to F3 (F2 if no failing test exists).
- **Design discussion** → analysis only; no fix unless the user asks.

## Deep-check routing — load only on trigger

| Trigger | Load |
|---|---|
| value seems wrong before the suspect; one merge/filter/guard blamed | `references/deep-checks.md` §1.1 |
| a gap dismissed because one consumer has a guard | `references/deep-checks.md` §1.5 |
| state S recommends action A (message, modal, "run X to recover") | `references/deep-checks.md` §1.6 |
| config-field search across file types, or a cross-repo claim | `references/deep-checks.md` General rules |

## Skip

Use `codebase-impact-analysis` alone unless both a cause check and blast-radius awareness are needed. Entry B stops at analysis when no defect is confirmed; Entry C stops at analysis by default. Loading this skill is never a reason to manufacture a fix.

## Not included

No `investigate` dependency, gstack preamble/telemetry, DEBUG REPORT, or duplicated tool/depth policy — those belong to the retired skill or to `codebase-impact-analysis`.
