# Impact profile template

An impact profile is the only place project-specific facts are allowed to live. The skill supplies the
*method* (how to detect cross-boundary impact); the profile supplies the *map* (which repos, entry points,
flows and words this particular product uses). Keeping them separate is what lets one shared skill serve
every project and every agent harness without edits.

## Where to put it

The profile contains private local knowledge (machine paths, repo layouts, user identity) — **it must not
be committed to a public repo**. Preferred homes are git-ignored local locations; verify with
`git check-ignore -v <path>` before writing, and add an ignore rule on the *filename* (`impact-profile.md`)
so any future placement is covered too. Sanitize content regardless of location: repo names relative to
the common parent instead of absolute paths, no usernames/emails/vault directory names that identify
personal data. Full policy: `setup-gate.md` §0d-privacy.

| Situation | Location |
|---|---|
| Single repo, local-only (default) | `<repo>/.workbuddy/impact-profile.md` — git-ignored by construction |
| One repo, one harness, harness dir already gitignored | `<repo>/.qoder/skills/impact-profile/SKILL.md` (add `name` + `description` frontmatter so it auto-loads) |
| Several sibling repos forming one product | **One** file at their common parent: `<parent>/.qoder/impact-profile.md` — every repo session finds it via the ancestor walk, no per-harness copies |
| Team-shared by explicit user decision (private repos only) | `<repo>/docs/impact-profile.md`, fully sanitized per §0d-privacy rule 3 |

Content rules:

- Record **symbols, flows, repos and relative paths** — not `file:line` locators. Line numbers rot within days and
  a stale profile looks authoritative.
- Fill every section from verified code (`get_architecture`, `search_graph`, `search_code`), never from naming,
  directory layout or memory.
- Anything unverified goes under "Open unknowns" as a written question — do not invent an answer to fill the table.
- Re-verify after topology changes (new repo, new dispatch mechanism, renamed entry point). A profile is
  evidence about where to look; it is not evidence about what the code does today.

Write-back discipline (how this file is meant to be maintained by analysis runs, not written once):

- **Fix, don't fork.** A changed entry point replaces its row; a retired flow is deleted. Two contradicting
  rows make the profile worse than absent.
- **§7 and §8 are the growth surface.** Every real escape appended to §7 and every gap recorded in §8 makes the
  next analysis cheaper. A profile that never changes is either perfect or dead — usually dead.
- **Gaps are recorded, not remembered.** If an analysis had to discover a fact that should have been here, that
  fact goes in §8 (or straight into its table once verified). A gap that keeps reappearing is the strongest
  signal the profile is under-specified.
- **Never write what you did not verify.** Guessed rows look authoritative and poison every later analysis that
  trusts them; put the question in §8 instead.

---

## 1. Repos in this product

| repo dir | cbm project name | role (frontend / api / dispatcher / agent / infra) | index together? |
|---|---|---|---|
|  |  |  |  |

Rule to make explicit: which repos must be indexed together for a delivery-flow analysis, and which are
irrelevant to it. This is the input to the multi-project freshness check.

## 2. Entry points per flow

The symbol that *starts* each user-facing flow, plus the repo it lives in. Downstream analysis starts here and
walks down; it never starts from the changed function.

| flow | entry symbol | repo | kind (route / stream / workflow / consumer / cron) |
|---|---|---|---|
|  |  |  |  |

## 3. Dispatch mechanisms

What carries work between the entry point and the executor. Record the **registration call** you actually found
(subscribe / register / queue declaration), not the mechanism you assume exists.

- RPC streams: `<service>.<method>` — stage constants: `<list>`
- Event bus / topics: `<topic>` → consumer `<handler>` in `<repo>`
- Workflow engine: task queue `<name>`, activities `<list>`
- Cron / scheduled jobs: `<entry>`

## 4. Persisted-model ownership

Which types, payload blobs, hash/version columns and platform-owned tables the upgrader maintains, and the type
that performs upgrades. This is what makes signal S5 decidable without guessing.

- upgrader type: `<pkg>.<Type>`
- model payload / extension blob: `<field or table>`
- version / hash columns: `<columns>`
- domain metadata tables: `<tables>`

## 5. Flow vocabulary

The words the business uses, and the identifier each maps to. Used to name UI test scenarios and to recognize
which flows a shared executor serves.

| business term | identifier | notes |
|---|---|---|
|  |  |  |

## 6. Frontend layout

- Generated-code directories to ignore in the direct-caller check (e.g. `src/api/gen/`, `src/services/rpc/gen/`):
  `<paths>`
- UI directories where a hit is a real caller: `<paths>`
- API client layer: `<paths>`

## 7. Known failures

The most valuable section. One short entry per real escape — what the analysis concluded, what was true, and
which gate would have caught it. Keep the case; drop the line numbers.

### <case name>
- **Concluded:** …
- **Actually true:** …
- **Gate that would have caught it:** `CB-FE` / `CB-ASYNC` signal `<n>` / `CB-GATE` question `<n>`

## 8. Open unknowns (gap ledger)

Questions this profile cannot answer yet, each with where to look next. Every analysis run that needed a fact
missing from this file appends it here; an entry is **deleted** once it is verified and moved into its proper
table. A file whose §8 only grows and whose tables never change indicates nobody is writing back.

An empty section right after the first write-back is a signal the profile was written from assumptions rather
than from code.