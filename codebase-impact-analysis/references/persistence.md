# Post-analysis persistence (profile + memory)

Two persistence targets with two different lifetimes. Choosing the wrong one is exactly why a skill "never gets smarter": topology parked in memory dies with the session and is invisible to the next agent, while volatile conclusions parked in the profile rot into misleading claims.

| Finding from this run | Goes to | Why |
|---|---|---|
| repo membership, entry points, dispatch mechanism / stage constants, generated-code dirs, domain vocabulary | **Impact profile** (Step 0d location in `setup-gate.md`) | topology outlives the session, and every later agent needs it |
| a specific verified call chain, caller-existence verdict, protection-coverage verdict | **Memory** | true now, may change with the code |
| a user-confirmed business rule | profile §5 when it describes the product's flows, else memory | flows are product topology |
| a real escape / a scenario the analysis nearly missed | profile §7 known failures | becomes the next agent's warning |

## Profile write-back gate (opt-in)

A profile is a **cache for long-lived structural knowledge** on products that will be analysed again. It is not a required artifact of every run. A one-off analysis owes no profile; an empty profile created from guesses is worse than none. State one line in the report:

- `profile: found @ <path> — unchanged` (or `updated`, listing changed rows);
- `profile: absent — write-back skipped (no durable topology need)`;
- `profile: write-back offered — <path>` when verified new facts were offered but not written.

Write back **only** when at least one applies:

1. the user asks to record or maintain the profile;
2. this run verified a durable topology fact that changes a later agent's answer (product boundary, entry point, dispatch mechanism, generated-code dir, domain vocabulary) **and** the product is expected to be analysed again;
3. an existing profile was read and is stale — fix it in place rather than leaving a contradictory row.

**One profile per product.** Use Step 0d discovery order in `setup-gate.md`. If more than one `impact-profile.md` exists in the workspace / ancestor chain, list them and ask which is canonical before writing; do not silently maintain two. Observed failure mode: two agent-chat profiles (`.data/` and `.workbuddy/memory/`) diverged on cross-run reuse and `run_id` semantics, so a later agent could cite either version. An existing stale profile still gets fixed in place without asking, because leaving a known-wrong row is worse than correcting it.

When a write is due, use `references/impact-profile-template.md` at the Step 0d location (default: a **git-ignored** local dir, e.g. `.workbuddy/impact-profile.md`; ancestor common parent for a multi-repo product) and include **only** verified facts; unverified items go to §8 as written questions. **Privacy gate before write:** `setup-gate.md` §0d-privacy — check-ignore the target, confirm repo visibility, sanitize paths/usernames. A profile committed to a public repo (or merged into a tag-reachable history) is a privacy incident that a later removal does not undo.

Rules that keep a profile worth reading:

- **Exactly three sections** — (1) product membership and boundary, (2) stable topology and vocabulary, (3) known failures with a `verified:` date. See `references/impact-profile-template.md`. No delivery-status ledger, no `file:line`, no current-code verdicts, no open-unknowns ledger, no copied chronology. A profile is a map, not a journal.
- **Prune before citing.** Check referenced paths still exist, check for contradictions between rows and between profiles, re-verify known failures older than 30 days, and ask which profile is canonical if more than one exists. Report `profile: pruned — <rows>` when changed.
- **Fix, don't fork.** A changed entry point replaces its row; a retired flow is deleted. Never append a second contradicting row.
- **Only verified facts.** A profile written from guesses is worse than none.
- **Verify the write itself.** After any write, read the file back and assert the exact new rows are present. A non-throwing `str.replace`, a changed mtime, or a successful script exit is not proof — an unmatched anchor silently returns the original string. Report `updated` only after readback.
- **If you cannot write files and a write is due**, emit a paste-ready block labeled `PROFILE-UPDATE → <target path>` with the exact rows. If no write is due, no block is needed.

## Memory (volatile conclusions)

After conclusions are verified against code via MCP tools, persist the volatile ones for cross-session reuse. Analysis reads code; memory writes conclusions.

**Store only conclusions verified against actual code** (`trace_path`, `get_code_snippet`, `search_code`) or confirmed by the user:

- function async-reachability classification
- frontend caller existence verdict
- protection coverage verdict
- cross-project async flow conclusions
- business rules (user-confirmed) — store as `project_introduction` with a "user-confirmed" tag, or in the impact profile when they describe delivery topology

**Do NOT store** anything that changes with code state: `file:line` locators, risk verdicts, raw `trace_path` results.

**How to store:** `UpdateMemory(action='create', category='project_introduction', keywords='<function name>, <domain concept>')` with the verified conclusion.

**If this harness has no memory tool:** the durable half still lands in the profile. For the volatile verdict, state it in the reply as `MEMORY-TO-STORE (optional): <fact>`. Never fabricate a tool call the harness does not expose.

**When NOT to store:** inconclusive/partial analyses; duplicates; facts not passing verification gates; topological facts (those belong in the impact profile, not memory — memory is not versioned).

> Test for "did this run leave the repository smarter?": a second agent with no access to this session and no memory store must answer the same question faster **because of what was written to disk** (the profile). If the only artifact is a chat reply, the run was not reusable.

> Memory stores verified conclusions, not working hypotheses.
