# Impact profile template

An impact profile is the only place project-specific facts are allowed to live. The skill supplies the *method*; the profile supplies a **thin map** of this product: which repos are in one delivery chain, which entry points and dispatch mechanisms are stable, and which real failures are worth warning the next agent about. Keeping them separate lets one shared skill serve every project without edits.

## Where to put it

The profile contains private local knowledge — **it must not be committed to a public repo**. Preferred homes are git-ignored local locations; verify with `git check-ignore -v <path>` before writing, and add an ignore rule on the *filename* (`impact-profile.md`) so any future placement is covered. Sanitize regardless: repo names relative to the common parent, no usernames, emails, vault names or machine paths. Full policy: `setup-gate.md` §0d-privacy.

**One profile per product.** If the ancestor walk finds more than one, list them and ask which is canonical before writing. Do not silently maintain two — two agent-chat profiles diverged on cross-run reuse and `run_id` semantics, so a later agent could cite either version.

| Situation | Location |
|---|---|
| Single repo, local-only (default) | `<repo>/.workbuddy/impact-profile.md` — git-ignored by construction |
| Several sibling repos forming one product | **One** file at their common parent — every repo session finds it via the ancestor walk |
| Team-shared by explicit user decision (private repos only) | `<repo>/docs/impact-profile.md`, fully sanitized per §0d-privacy |

## Content policy — exactly three sections

This is a **map, not a journal**. Garry Tan cut a 20,000-line CLAUDE.md to a 200-line resolver after the model got slower and less accurate; the knowledge stayed, but it stopped being loaded every turn. The same applies here: a profile that records everything decays into a junk drawer.

**Allowed:**

1. **Product membership and boundary** — which repos belong to one delivery chain, which are consumed one-way, which are out of product. This is the input to multi-project freshness checks and to cross-repo stitching; the graph does not infer it.
2. **Stable topology and vocabulary** — entry points, dispatch mechanisms, persisted-model ownership, generated-code dirs, and the business-term → identifier mapping. Symbols and relative paths only.
3. **Known failures with a verification date** — one short entry per real escape: what was assumed, what was actually true, which gate would have caught it, and `verified: YYYY-MM-DD`.

**Forbidden:**

- `file:line` locators — they rot within days and a stale locator looks authoritative;
- delivery status and progress ("已交付", "未接线", "下一步", PR/issue numbers) — a status outlives its fix and becomes a false claim;
- conclusions or risk verdicts about current code — that is memory material, or nothing;
- long prose chronology, copied chat summaries, or any fact not re-verified against code;
- separate "open unknowns" ledgers — unverified questions are re-derived from code, not parked.

Rule of thumb: if a row would still be true after the next merge, it may belong here. If it describes what happened in a merge, it does not.

## Prune gate — run before citing a profile

A profile is assumed stale until cheaply checked. Before using any row:

1. **Path check** — for every referenced file or directory, confirm it still exists. A missing path is `STALE: <key> references deleted file <path>`; remove or correct the row.
2. **Contradiction check** — same key with opposite insight, or a row contradicted by the current graph, is `CONFLICT`; keep the newer verified version, delete the older.
3. **Age check** — re-verify any `known failures` entry older than 30 days against current code before citing it; update its `verified:` date or delete it.
4. **Multi-profile check** — if a second `impact-profile.md` exists in the workspace/ancestor chain, stop and ask which is canonical; never merge two live profiles silently.

If pruning changed the file, report `profile: stale — <what>` / `profile: pruned — <rows>` in the analysis report. If it did not, report `profile: found @ <path> — unchanged`.

## Write-back discipline

Write back only under the opt-in gate in `persistence.md`. When you do:

- **Fix, don't fork** — a changed entry point replaces its row; a retired flow is deleted. Never append a second contradicting row.
- **Only verified facts** — from `get_architecture` / `search_graph` / `search_code`, never from naming, directory layout, or memory.
- **Keep it thin** — if a section is growing into a chronology, it has crossed from map into journal; delete the history and keep the current shape.

---

## 1. Product membership and boundary

| repo dir | cbm project name | role | index together? |
|---|---|---|---|
|  |  |  |  |

State explicitly: which repos must be indexed together for a delivery-flow analysis, which are one-way consumers, and which are out of product. The graph has no edge for npm imports or runtime module loading, so this declaration — plus locators on both sides of any hop — is what makes a cross-repo claim legitimate.

## 2. Stable topology and vocabulary

Entry points per flow (symbol + repo + kind), dispatch mechanisms actually registered, persisted-model ownership, generated-code directories to ignore, and the business-term → identifier mapping.

| flow | entry symbol | repo | kind |
|---|---|---|---|
|  |  |  |  |

| business term | identifier | notes |
|---|---|---|
|  |  |  |

Keep prose to one line per mechanism. No `file:line`, no status, no verdict.

## 3. Known failures (verified)

### <case name>
- **Assumed:** …
- **Actually true:** …
- **Gate that would have caught it:** …
- **verified:** `YYYY-MM-DD` (re-verify if older than 30 days)

One short entry per real escape. Keep the case; drop the line numbers and the chronology.
