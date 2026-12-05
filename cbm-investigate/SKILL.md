---
name: cbm-investigate
description: Thin router for graph-backed direct bug fixing with blast-radius awareness. Use when a bug report needs a read-only cause check before a fix, an impact analysis surfaces a real defect to fix now, or a design discussion needs structural context before proposing changes. No dependency on the retired gstack /investigate skill.
---

# cbm-investigate — thin direct-fix router

gstack retired `/investigate` in v1.98.0.0 (GST-1717): +2.8pp pass rate (95% CI -5.8 to +11.4), ~43% higher cost per passing fix. The replacement is not a new skill — it is one read-only cause check, a failing test if still unclear, then the root-cause fix and a rerun. Source: https://github.com/garrytan/gstack/blob/main/CHANGELOG.md (1.98.0.0).

This file is a **resolver**: small enough to load every time, with deep rules routed on demand.

## Step 0 — preflight

Locate and load `codebase-impact-analysis` only. Emit its freshness table before the first graph query. Its MCP gate governs all structural queries; tool names are hints, not contracts — match on capability. No download or reconstruction of `investigate`. If this skill cannot be located or loaded, stop; do not fall back to Grep/Read for in-scope targets.

## Flow — F1 → F2 → F3

- **F1 — one bounded read-only cause check.** Symbol lookup + inbound trace around the suspect; no source edits. Run the full Workflow 1 (depth widening, outbound trace, cross-service boundary) only on a risk signal: multi-file / module boundary, unknown or wide caller set, or an explicit request for impact scope.
- **F2 — failing test if still unclear.** If F1 yields no cause with a `file:line` locator, write a focused test that reproduces the bug and confirm it fails before any source edit.
- **F3 — fix and rerun.** Minimal root-cause fix, rerun the failing test, then the relevant suite. Report: cause + locator, test, fix, rerun outcome.

## Scope gate

Before F3, if the graph shows a wide or cross-service blast radius, or the fix would touch more than 5 files, surface it and ask about scope.

## Entry selection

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
