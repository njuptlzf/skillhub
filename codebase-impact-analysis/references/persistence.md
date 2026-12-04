# Post-analysis persistence (profile + memory)

Two persistence targets with two different lifetimes. Choosing the wrong one is exactly why a skill "never gets smarter": topology parked in memory dies with the session and is invisible to the next agent, while volatile conclusions parked in the profile rot into misleading claims.

| Finding from this run | Goes to | Why |
|---|---|---|
| repo membership, entry points, dispatch mechanism / stage constants, generated-code dirs, domain vocabulary | **Impact profile** (Step 0d location in `setup-gate.md`) | topology outlives the session, and every later agent needs it |
| a specific verified call chain, caller-existence verdict, protection-coverage verdict | **Memory** | true now, may change with the code |
| a user-confirmed business rule | profile §5 when it describes the product's flows, else memory | flows are product topology |
| a real escape / a scenario the analysis nearly missed | profile §7 known failures | becomes the next agent's warning |

## Profile write-back gate (mandatory)

Before the final report is delivered, choose one of these four and **state it in the report**:

1. **Profile found, still accurate** → `profile: unchanged — 0 new facts`. Any gap goes to §8; say how many.
2. **Profile found, incomplete or stale** → edit in place: replace the wrong row, delete the retired flow. List changed rows. Never append a second contradicting row.
3. **No profile** → create it from `references/impact-profile-template.md` at the Step 0d location (default: a **git-ignored** local dir, e.g. `.workbuddy/impact-profile.md`; ancestor common parent for a multi-repo product), containing **only** what this run verified. Everything unverified goes to §8 as a written question. **Privacy gate before this write:** `setup-gate.md` §0d-privacy — check-ignore the target, confirm repo visibility, sanitize paths/usernames. A profile committed to a public repo (or merged into a tag-reachable history) is a privacy incident that a later removal does not undo.
4. **You cannot write files** → emit a paste-ready block in the reply, fenced and labeled `PROFILE-UPDATE → <target path>`, containing the exact sections/rows to add. This is a hard requirement — skipping it means the next agent starts from zero.

Rules that keep a profile worth reading:

- **Fix, don't fork.** A changed entry point replaces its row; a retired flow is deleted.
- **No `file:line`, no risk verdicts, no PR-specific facts** — those are memory material or nothing.
- **Only verified facts.** A profile written from guesses is worse than none.
- **The growth surface is §7 (known failures) + §8 (open unknowns).** Each real escape and each gap is one line richer. That is how the skill improves — not by growing SKILL.md.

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
