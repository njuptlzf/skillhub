# Step 0 — Index freshness + MCP gate

**Read this file before the first MCP call of every run.** It is the mandatory setup gate for all workflows. Start with §0a-scene (pick the WSL or Windows MCP instance by workspace path), then §0a.

## 0a. Hard MCP verification gate

The first MCP call in this skill must be an actual codebase-memory (cbm) call — `list_projects` is the natural choice since it's needed next anyway. A prerequisite file read (locating the entry point below) is not an MCP call, so it neither satisfies nor violates this gate.

**Resolve the call entry point first — never hardcode a server name, a tool name, or a host path.** How cbm is exposed differs per agent and per machine, so identify the **shape**, not the name:

1. Inspect the tool list already available in this session. That list is the only portable signal — every MCP-capable agent exposes one, whatever the product. Do not treat any host-specific path as primary evidence: if `mcps/<server>/SERVER_METADATA.json` happens to exist (Qoder-family hosts), it is a convenience shortcut for cross-checking, never a required step.
2. Classify by **argument shape**, not by name. Tool names differ across agents (some prefix as `mcp__<server>__<tool>`, some expose bare names), but the shape does not:
   - **Proxy shape** — a tool taking `tool` + `args`, whatever it is called (`mcp`, `mcp__<something>`, `mcp-proxy`, …). Call it as `{tool: "search_graph", args: {...}}`. This covers both a namespace proxy dedicated to one downstream server and a generic gateway routing to many.
   - **Direct shape** — a tool whose arguments are cbm's flat field vocabulary: `project`, `name_pattern`, `function_name`, `repo_path`, `label`, `file_pattern`, `depth`, `direction`, `pattern`, `diagnostics`. If a tool takes these fields directly, it is a cbm tool whatever it is called. Call it directly with flat arguments.
     **Judge by fields, never by a name list.** Do not test membership against an enumerated set of tool names — the set changes between versions (0.9.0 exposed 8 tools, 0.12.1 exposes 17) and any name list written into this file silently rots into a false negative. A tool renamed or added in a future version must still be recognised by its argument vocabulary.
   - **CLI shape** — no cbm tool in the list at all, but `which codebase-memory-mcp` resolves: `codebase-memory-mcp cli <tool_name> --args-file <path>` (raw JSON string args are deprecated). This is a **fallback, not the preferred entry point** — MCP is preferred where available because it returns `structuredContent` and keeps the anti-degradation rule auditable by tool name. The CLI prints a `level=info` line before the JSON payload, so parse from the first `{` onward.
   - **Unrecognised shape** — a cbm tool exists but its arguments fit neither shape: query that agent's own describe/help facility for its schema. Never guess the argument shape, and never conclude unavailability from a failed guess.
3. **Do not match on a specific server name.** A name absent from this session's list is not evidence that cbm is unavailable — an agent that never exposes the name `codebase-memory-mcp` may still provide the full capability through a proxy or the CLI.

The verification call is not just "get the project name" — it is proof that the cbm tools genuinely exist in this session, not merely that this skill's *text* has been loaded.

**Do not pre-read MCP tool JSON schemas.** The MCP tool definitions are already loaded in the session — calling `list_projects` directly is both the verification gate and the first real query. The capability index in SKILL.md says which tool family to reach for; the tool's own description says which arguments it takes. Only read a `mcps/*/tools/*.json` schema file if a complex tool's parameters are genuinely unclear after consulting both, and even then, once per conversation is enough — not before every call.

- If the call succeeds and returns tool output (even an empty project list): the MCP server is live, proceed.
- **Distinguish the three failure classes — they require three different responses.** In order of frequency:
  1. **Wrong entry point** — `50001` / `not found` / `unknown server` / `serverName not found`. The name used does not exist in this session. NOT a gate failure: re-read the mounted-server list, pick the correct shape, retry. Do not report "MCP not connected", do not downgrade to grep — a wrong name proves nothing about connectivity.
  2. **Cache-directory lock** — `active account daemon uses a different cache directory` / `CBM could not start because…`. A competing cbm session holds the account lock. The graph and its indexes are intact and readable; only *new* clients are blocked. This is a configuration conflict, not an outage — see §0a-lock. Never report it as "MCP unavailable".
  3. **Genuine connectivity failure** — timeout, refused connection, or no cbm-capable server in the mounted list at all. Only this one stops the run.
- **Only class 3 counts as gate failure.** In that case: **stop immediately**, and treat any sign that the agent is about to substitute a generic search/grep/glob tool instead of the named cbm tool as a defect to surface rather than a workaround to apply. Do not continue the workflow using generic code search as a silent replacement — that produces output that looks like this skill ran (file:line hits, code snippets) but is actually unindexed grep with none of the graph guarantees (blast radius, call-graph completeness, risk classification) this skill exists to provide. Tell the user explicitly: "no cbm-capable MCP server is available in this session — I can't run the graph-based analysis this skill requires. Check your agent's MCP server configuration and connection status, or I can fall back to plain code search if you'd rather proceed without the graph." Let the user choose the fallback explicitly; never choose it silently on the agent's behalf.
- A giveaway that this gate was skipped, after the fact: if the trace shows generic tool names ("Searched codebase", "Grepped code", "Searched files") with no `list_projects`/`search_graph`/`trace_path` calls anywhere, the MCP tools were never actually invoked regardless of what this skill's text says to do.

## 0a-lock. Cache-directory conflict (the third failure class)

cbm enforces **one cache directory per account daemon**. A second client that asks for a different `CBM_CACHE_DIR` cannot start, and reports:

```
CBM could not start because the active account daemon uses a different cache directory
(active cache <hash-A>; requested cache <hash-B>). …
```

This is not an outage. Read it correctly:

1. **The data still exists.** Indexes are plain SQLite files under each cache dir. A lock tells you *which* dir is currently owned, not that anything was lost. Do not rebuild, do not delete, do not conclude "index unavailable".
2. **Only new clients are blocked.** Sessions already attached to the owning daemon keep working. That is why a run that worked ten minutes ago can fail now — the environment changed, the skill did not.
3. **Find the live dir instead of guessing.** The hash is opaque, but each daemon carries its own env:
   ```bash
   for p in $(pgrep -f codebase-memory-mcp); do
     echo "pid=$p $(tr '\0' '\n' < /proc/$p/environ | grep '^CBM_CACHE_DIR=' || echo '(default)')"
   done
   ```
   Multiple distinct `CBM_CACHE_DIR` values in that output *is* the conflict. The one held by the daemon is the one you must use.
4. **Never kill a daemon to win the lock.** It is session-managed on purpose; killing it disrupts whatever editor or agent owns it, and the next launch re-creates the same conflict. The legitimate fixes are the user's call: close the competing session, or point every client's config at one cache dir.
5. **Report it as a config finding, with the remedy.** Say: index `<project>` is intact under `<dir>`, a competing session at `<other dir>` holds the account lock, new cbm sessions cannot start until one of them is closed or the configs are unified. Then offer to proceed read-only (inspect the SQLite indexes directly for counts/state) — never silently downgrade the whole analysis to plain grep.
6. **Cross-check the declared config while you are here.** If the mounting config (e.g. `~/.workbuddy/mcp.json`) declares a `CBM_CACHE_DIR` that no live daemon uses, that server will fail to start on every future session — worth surfacing even when today's run found another way in.

**The empty-list variant — the quieter version of the same bug.** A client bound to the wrong directory may connect *successfully* and answer with a plausible empty result instead of an error:

- `list_projects` → `{"projects":[],"total":0}` + hint "No projects indexed. Call index_repository(repo_path=...)"
- any query → `{"error":"project not found or not indexed"}` + hint "Call index_repository first"

Both hints point at the destructive move: rebuilding a repository that is *already* indexed, into whichever cache dir currently owns the lock. Before acting on either hint, check for the twin:

1. Does another cbm instance in this session list the same repo **with node counts**? Windows and WSL instances are separate clients with separate caches (§0a-scene) — the same repo can be absent from one and fully indexed in the other.
2. On disk, does a project shard exist under another live cache dir, and does it hold nodes?
   `sqlite3 'file:<dir>/<project-shard>.db?mode=ro' 'select count(*) from nodes'`
3. Yes to either → the repo **is** indexed. The empty list is a binding problem, not a missing index. Report it; do not rebuild.

**Failure mode this prevents:** treating a fixable config conflict as "MCP server unavailable", telling the user the graph is gone, and either stopping or quietly producing grep output presented as graph-backed analysis. The empty-list variant adds a worse ending: a multi-gigabyte re-index started on a repo that was never missing, landing in the wrong cache dir and still invisible to the client that triggered it.

**The remedy that actually works (verified).** Project discovery is a **directory scan of `*.db`** in the cache dir — `_config.db` holds almost nothing (1 row in a fully-populated store) and is not a project registry. So pointing an instance at an existing index is a file operation, not a re-index:

1. Find the store that holds the project (the `*.db` named after the repo path, or the lock's owning dir from §0a-lock).
2. Copy `<project>.db` (+ `-wal` / `-shm` if non-empty) into the directory the instance is actually using.
3. Re-call `list_projects` — the running session picks it up without a restart. Measured: 4 project DBs totalling 2.2 GB copied in 6 s, and all four appeared immediately with correct node/edge counts.

This is strictly cheaper and safer than `index_repository`, which on a 200 k-node repo costs minutes and writes a second copy anyway. Do not use it to paper over a genuine index gap — only to re-bind an index that already exists.




## 0a-scene. Workspace scene routing (WSL vs Windows)

When a harness mounts more than one cbm-capable MCP (typical: one instance per host environment, each with its own cache dir), pick the instance **by workspace path shape first**, then run 0a's argument-shape resolution inside that instance:

| Workspace root path | Scene | Graph-query MCP | Sandbox-exec MCP |
|---|---|---|---|
| `//wsl.localhost/<distro>/...`, `/home/...`, in-WSL `~` | WSL | the WSL-side instance — **resolve its cache dir from the running daemon (§0a-lock), never assume `/home` or `/root`** | the WSL-side exec server, if one is mounted |
| `C:\...`, `D:\...` or other Windows drive path | Windows | the Windows-side instance | the Windows-side exec server, if one is mounted |

Routing rules:

1. Decide by the **workspace root**, not by where the tool process happens to run. A Windows-hosted agent with a `//wsl.localhost/...` workspace is a WSL scene.
1a. **The instance is the unit of multi-repo analysis.** All projects you compare must belong to the **same** cbm server: one instance indexes its own repos, another instance cannot see them. "Multi-repo analysis" therefore means *N projects on one instance* — never a chain spliced across two instances, and never "the WSL instance is empty, so use the Windows one" for a WSL workspace. If the scene's instance cannot see the repo, that is a binding problem to fix (§0a-lock), not a reason to switch servers mid-run.
2. Stay on one instance for the whole run — never mix cache dirs mid-analysis, or HEAD freshness and impact-profile write-back land in different stores.
3. Names are harness-specific. Cross-check the chosen entry point by argument shape (0a) **and** by the `CBM_CACHE_DIR` env in its config; a name missing from the tool list is not proof the environment is unavailable.
4. **An execution server is not a graph server.** A sandbox/exec MCP (whatever your harness calls it) exposes shell execution and context compression — not `search_graph` / `trace_path`. Use it as the execution layer; never as a substitute for graph query.

**Verify host facts on every run; never carry them here.** Which instances are mounted, what cache dir each one uses, which binary version is installed, which exec server exists — that is machine state. §0a and §0a-lock derive it per run, and §0d records what matters into the project's impact profile. A version/path table in this file goes stale silently and then actively misleads the next run.

## 0b. Once the gate passes — HEAD-based freshness check

The goal is to skip rebuilding when the index is already current, and only rebuild when the indexed HEAD diverges from the working-tree HEAD. This is a 2-call, sub-second deterministic check — far cheaper than blindly re-indexing every time, and far more trustworthy than guessing from "the diff looks large."

1. **`list_projects`** → get the exact `project` name (don't guess from the folder name). The output also carries each project's `git.head_sha` and `git.branch`, but don't use `list_projects`'s SHA for the freshness decision yet — it doesn't report whether an index build is *in progress*. You need `index_status` for that.

2. **`index_status(project="<name>")`** → confirm the index is **idle**. Check the `status` field:
   - `status: "ready"` → index build is complete; proceed to step 3.
   - `status: "indexing"` (or any non-ready value) → a watcher or prior call is still building. **Do not query the graph yet** — a mid-build graph returns partial/stale data silently. Poll `index_status` every ~5-10s until it returns `"ready"`.
   - Project not in `list_projects` at all → **do not jump to step 4 yet.** First rule out the empty-list variant of §0a-lock: the repo may be fully indexed under a different cache dir. Only a repo confirmed never-indexed anywhere goes to step 4.

3. **HEAD comparison — the decisive check.** Run `git rev-parse HEAD` (Bash) in the repo root and compare the SHA against `index_status`'s `git.head_sha` field. This comparison is only trustworthy *after* step 2 confirms `status="ready"` — a mid-build `head_sha` can lag behind the actual index state.
   - **Never issue step 2 and step 3 in the same parallel tool block.** Sending `index_status` and `git rev-parse HEAD` side by side feels faster but silently drops the `status="ready"` precondition — you end up comparing a SHA you have not yet proven trustworthy. Sequence them: `index_status` → read `status` → only if `ready`, then `git rev-parse HEAD`.
   - **A freshness verdict derived from `list_projects`'s `git.head_sha` (instead of `index_status` + `git rev-parse HEAD`) counts as gate NOT passed.** `list_projects` conveniently returns both `head_sha` and `branch`, which makes `index_status` feel redundant — it is not. That return value cannot report an in-progress build, so it must never be the basis of a verdict.
   - **SHA matches** → index is current. **Skip straight to querying.** No rebuild needed.
   - **SHA differs** → index is stale (commits landed after the last build). Proceed to step 4.
   - `git.head_sha` is `null` → the project was indexed from a non-git snapshot or git metadata was lost. Treat as stale; proceed to step 4.

4. **Rebuild (only when stale / not indexed):** `index_repository(repo_path="<root_path>")`. **Two gates run before a repo's first index — in this order.**

   **4a. `.cbmignore` must exist. Write one if it does not.** It layers on top of `.gitignore`, so what it catches is precisely the untracked-but-unignored junk `.gitignore` misses:

   ```gitignore
   # scratch / temp trees
   .temp/  tmp/  temp-*/  .scratch/
   # agent / editor state dirs — add the ones your toolchain creates
   .claude/  .qoder/  .cursor/  .vscode/  .idea/  .agents/  .swarm/
   # generated code
   gen/  generated/  api/gen/  api/pb/  web/gen/
   # build output, deps, archives
   dist/  build/  out/  target/  bin/  node_modules/  vendor/
   *.tar  *.tar.gz  *.tgz  *.zip  *.oci.tar
   ```

   Then prove it did something: `index_status` reports `ignored_files_total`, and the node count should drop wherever junk existed. **Measured cost of skipping this gate:** one repo's graph was **63% a temp copy of third-party source** (135 029 of 212 933 nodes), and that pollution made a later run assert the wrong thing about what the repo *is* — it read as a Rust monorepo when it is a YAML template catalogue. A wrong index scope does not merely cost megabytes; it produces confidently wrong conclusions.

   **4b. Ask the user which mode — never pick silently.** When the index does not exist yet, put the trade-off in front of them instead of choosing:

   | mode | what it does | measured effect |
   |---|---|---|
   | `full` | every file surviving `.cbmignore`, plus semantic edges | completeness first — the right default for a skill whose promise is "no missed call site" |
   | `moderate` | adds the indexer's own file filter on top | one frontend repo: −48 directories, 16 633 → 6 807 nodes (−58%); a filtered file is a missed caller |
   | `fast` | also drops semantic edges | semantic edges were 0.7% of a 1 M-edge graph, ~65 MB of vectors; only when similarity search will never be used |

   **4c. One mode for the whole project family.** There is **no per-repo mode setting**: `config get index_mode` errors, `config list` has no such key, and `index_mode` in `index_coverage_meta` is a *record* of the last build, not a setting. A mixed-mode family therefore cannot be expressed in config — it exists only as long as someone remembers to pass different arguments on every rebuild. Don't build that. Pick one mode, apply it to every repo in the family, and state it in the report.

   **Operational notes:**
   - **A large repo is not a blocking call.** 10 k files / 1 M edges will outlive a client's per-call deadline. Use `async: true`, then poll `index_repository(status: true, repo_path=…)` until `succeeded` / `failed` / `cancelled`. An interrupted blocking index is what leaves `.corrupt` shards on disk — observed at 888 MB on exactly such a project.
   - **Extensions are silent.** Framework suffixes (`.tpl`, `.tpl.yaml`, `.blade.php`, …) must be declared in the repo's `.codebase-memory.json` under `extra_extensions`; an unrecognised language is skipped without an error.
   - **Infra / K8s repos answer to different tools.** The useful surface is `search_graph(kind=…, namespace=…)` plus `trace_path(mode="topology" | "deploy" | "run")`, not the call graph. Do not promise a complete deployment graph either: cbm models only a fraction of manifests as `Resource` nodes — measured 222 `Resource` against 21 092 YAML-backed nodes in one repo.
   - `index_max_files` / `index_max_source_mb` cap runaway discovery on very large trees.

5. **Post-rebuild verification:** `index_status(project="<name>")` one more time — confirm `status="ready"` **and** `git.head_sha` now equals `git rev-parse HEAD`. Only then is the graph safe to query. If the SHA *still* doesn't match (e.g. a concurrent commit landed during indexing), repeat from step 4.

**Why not just trust `auto_watch`? Because for most projects it does not exist.** Verified behaviour (0.12.1): `index_status.watch` reports `{watched: false, reason: "not_session_project"}` for every project except the one the current MCP session is bound to — `auto_watch` is a *per-session* watcher, not a per-project service. So for a repo you merely have an index of, nothing is refreshing it, however recently it was indexed. Even for the session's own project the watcher is best-effort and can lag — large diffs, restarts, file-event storms, or it simply being switched off. The HEAD comparison is therefore not a belt-and-braces extra; for non-session projects it is the **only** freshness signal there is. Skipping it means risking a blast-radius report built on yesterday's call graph — the most dangerous failure mode, because it produces confident-looking output that is silently wrong.

**`watch.watched: true` is not a freshness signal either — measured.** A session-own project reported `watched: true, strategy: "pending"` while its index DB had not been written for **three days** and 10 commits had landed since. Treat `watched` as informational only. Freshness proof:
- **If git metadata is available:** the **index DB file's mtime** (under the cache dir, `<project>.db`) **and** `git rev-parse HEAD` == `index_status.git.head_sha`, together.
- **If `head_sha` is `null` / `is_git: false`:** the git baseline is unavailable **on this instance** (measured on Windows cbm 0.12.1 even for a freshly `git init`-ed clean repo, and **re-confirmed on 0.13.0 after upgrade — still null**). Do **not** attempt the HEAD comparison — it cannot succeed. In 0.13.0 `freshness.verdict:"unknown"` may suggest `reindex_to_record_indexed_checkout`, but a rebuild still leaves `indexed_checkout_sha:null`; skip that advice on such a machine. **Do not upgrade this observation into "cbm cannot read git"** — the root cause is undetermined, and a same-machine `CBM_CACHE_DIR` divergence between CLI and MCP was observed (see §0a-lock). Fall back to the **one-way mtime sentinel** in `analysis-rules.md` §Stale-index targets rule 2: `target_file.mtime > index_db.mtime` proves staleness; the reverse does not prove currency. For every text-content question on such a machine, route to `Read` on disk regardless (rule 3).

**Empty-graph guard (supplementary):** If `get_graph_schema` returns near-zero node counts for a project that should have code, that's a corrupted/empty index — rebuild via step 4 even if the HEAD SHA happens to match. This catches the rare case where indexing completed but produced no nodes (e.g. wrong repo path, permission error).

**Freshness verdict must be visible — never silent.** Before the first `search_graph` / `trace_path` / `search_code` / `get_code_snippet` call, emit one compact status table in the reply, one row per relevant project:

| project | working-tree HEAD | index head_sha | status | verdict |

`verdict` is exactly one of `current` / `rebuilt` / `not-indexed (flagged)`. The table is mandatory even when every row is `current` — silence is the failure mode being prevented here, because "checked and clean" and "never checked" are indistinguishable to the user. Keep it to the table: do not explain the mechanism, and do not add prose unless something was stale, rebuilt, or not indexed.

## 0b-multi. Multi-project freshness check

When the analysis touches more than one project (e.g., a backend service and its frontend client), the Step 0b freshness check must be repeated for **every** relevant project — not just the one currently open. A stale index in any one project silently returns wrong code, producing a confident-looking but incorrect conclusion.

1. After `list_projects`, identify all projects relevant to the analysis (not just the current workspace — check if the user mentioned a frontend, a second repo, or if the business flow crosses service boundaries).
1a. **Read each candidate's `index_status.cross_repo` while you are checking freshness — it decides what counts as evidence.** `{status: "never_run"}` means cross-repo linking has never been attempted for this project, so "no other service calls into this" is *unsupported*, not confirmed. `{status: "ran", projects_scanned: N, total_cross_edges: M}` is a real measurement. To produce the edges: `index_repository(mode="cross-repo-intelligence", target_projects=["*"])` on the repo whose boundary you care about — it is cheap (4 projects ≈ 3.6 s) and idempotent. Note what it can and cannot do: it resolves **service-boundary** edges (HTTP / async / gRPC / GraphQL / tRPC) only. Two repos coupled by a package import always measure 0, and that 0 is not a finding about the code — see `workflows.md` Workflow 5 for the text-anchored procedure instead.
2. **Workspace scan — automatic project discovery (a tool-call gate, not advice):** Do not rely solely on the user mentioning related repos, and do not treat this as something to do "if relevant" — it is a required tool call. Scan the workspace for sibling repositories that may be part of the same ecosystem:
   - Run `ls` on the parent directory of the current project root (e.g., `ls ..` from a repo root). This must appear as an actual executed command in the run, not an inferred conclusion.
   - Cross-reference discovered repos against `list_projects` **and against the impact profile's ecosystem table** (§0d). Only a profile member — or a repo with demonstrated coupling (`workflows.md` Workflow 5 Step 0) — belongs in the analysis. For those: present in `list_projects` → give it a freshness row; absent → `not-indexed (flagged)`, then either index it or state why this analysis does not touch it. For a **non-member** — a sibling that merely shares a parent directory — record one line `out of product: <repo>` and move on. **A sibling is not a member.** Marking every co-located repo as a "missing index" is exactly how an unrelated product gets dragged into a chain that does not exist.
   - **Ecosystem membership comes from the project's impact profile (Step 0d), never from this file.** For every repo the profile lists as a member of the same delivery flow (frontend / API server / agent / dispatcher / infra), that repo must be indexed — the async delivery chain is invisible when any hop's repo is missing from the graph.
   - If the changed code sits on an async-triggered path (see `CB-ASYNC` in `workflows.md`), every repo hosting a hop of that path (dispatcher, consumer, executor) must be indexed.
3. For each relevant project, repeat the exact sequenced check from 0b steps 2→3 — `index_status(project="<name>")`, confirm `ready`, **then** `git rev-parse HEAD` in that project's repo root, then compare SHAs. Per project, one at a time — never batched into a single parallel block, for the same reason called out in 0b step 3.
4. If any project's index is stale, rebuild it with `index_repository` before querying.
5. **Every** subsequent MCP call must explicitly pass `project="<project-name>"` — without it, tools may silently default to whichever project was indexed first, returning the wrong project's code with no warning.

**Failure mode this prevents:** Only checking the current project's index freshness while the frontend repo's index is one commit behind — the frontend query returns yesterday's code, and the analysis concludes "the frontend has no status gate" when the gate was added in the latest commit. A second failure mode: a relevant project (e.g., the event-consumer repo) is never indexed at all, making the entire async delivery chain invisible — the analysis confidently concludes "no frontend impact" when the change actually affects a deployment flow triggered by a frontend action.

## 0c. Cross-branch query — temporary worktree index

When the user asks about a branch different from the currently checked-out one (e.g. "主分支/main 上的升级流程" while on a feature branch), the current project's index reflects the feature branch — querying it returns the wrong code. The fix is a temporary worktree with its own index:

1. **Detect the mismatch.** Run `git branch --show-current` (or check `list_projects` output — the `branch` field shows which branch the index was built on). If the user's target branch ≠ current branch, proceed to step 2. If they match, skip this section entirely.

2. **Create a temporary worktree** at a fixed path (reuse the same path each time so incremental indexing kicks in):
   ```bash
   git fetch origin <target-branch>
   git worktree add /tmp/<repo>-<target>-worktree origin/<target-branch>
   ```

3. **Index the worktree as a separate project.** Call `index_repository(repo_path="/tmp/<repo>-<target>-worktree")`. This creates a new project (e.g. `tmp-<repo>-<target>-worktree`) distinct from the current-branch project. Wait for indexing to complete — do not query until `index_status` returns `ready`.

4. **CRITICAL — always query with the worktree's project name, never the current-branch project.** Every subsequent MCP call (`search_graph`, `trace_path`, `get_code_snippet`, `get_architecture`, etc.) MUST explicitly pass `project="<worktree-project-name>"`. The cbm watcher auto-indexes the worktree directory, but without an explicit `project` parameter, tools may silently fall back to the current-branch project — returning the wrong branch's code with no warning. This is the #1 failure mode of cross-branch analysis. If a query returns results that don't match what `git show <target-branch>:<file>` shows on disk, you almost certainly forgot the `project` parameter.

5. **Cleanup — delete the worktree and its index.** After the analysis is done:
   ```bash
   git worktree remove /tmp/<repo>-<target>-worktree
   ```
   Then always call `delete_project(project="<worktree-project-name>")` to delete the index. Temporary worktree indexes are always temporary, whatever the target branch — cbm indexing is fast and rebuilding is cheap. Keeping an index for a deleted worktree wastes disk and risks trusting stale data.

## 0d. Impact profile discovery

This skill is deliberately business-agnostic: it encodes *how* to detect cross-boundary impact, never *which* repos / entry points / domain terms a particular product uses. Every project-specific fact — ecosystem membership, known delivery entry points, event-bus and RPC names, domain vocabulary, past escape cases — lives in a per-project **impact profile** that is loaded on demand.

Look for the profile in this order; stop at the first hit:

1. The harness's **local (git-ignored) workspace dir**: e.g. `<workspace>/.workbuddy/impact-profile.md` — private by construction, harness-agnostic. **Preferred default.**
2. The harness's **project skills directory**: `<workspace>/.qoder/skills/impact-profile/SKILL.md`, or the equivalent (`.claude/skills/`, `.codebuddy/skills/`, …) — harness-specific, but auto-loaded. Only acceptable if that dir is gitignored.
3. **Ancestor walk — harness-agnostic, for a multi-repo product:** from the workspace root upward, take the first ancestor directory containing `.qoder/impact-profile.md` or `.workbuddy/impact-profile.md` (also accept `docs/impact-profile.md` when READ-only — see §0d-privacy before writing there). When the repos of one product are siblings (frontend / api server / agent / infra), keep **one** profile at their common parent: every repo's session then reads the same file, whatever harness or IDE is driving — no per-harness copies, no drift.
4. `SearchMemory` for the project's architecture / deployment-path entries. Fallback only — memory is not versioned with the repo and drifts.

## 0d-privacy. The profile must never enter a public repository

An impact profile by design accumulates **private local knowledge**: machine paths (`D:/work/...`, `/home/user/...`), vault/user directories, usernames and emails (often via cbm project names or repo listings), and structural maps of where a user's sensitive data lives. For any repo that is — or may later be — public, committing one is a privacy incident, not a documentation choice. Real case: a profile written into `docs/impact-profile.md` of a public plugin repo became reachable through the already-pushed release **tag tree** — tags cannot be moved and published releases cannot be unsent; only history rewrite + GitHub Support cache purge remains, which is impossible for a shipped version. The write that leaked cost more to remediate than any analysis gained.

Hard rules before **writing** a profile:

1. **Prove the ignore first.** `git check-ignore -v <target>` must exit 0 before the write, in every repo the path falls under. A rule on the *filename* (`impact-profile.md` in `.gitignore`) beats a rule on a directory — it protects the file wherever a later run decides to put it.
2. **Default to a git-ignored local dir** (`.workbuddy/impact-profile.md` or equivalent). If the user wants it shared across a team, that is their informed choice — say what the file contains (machine paths, usernames, data locations) and get explicit confirmation before writing into a tracked path.
3. **Sanitize regardless.** Inside a profile, prefer: repo *names* over absolute paths (resolve the common parent once, record `<parent>/repo-x`); never write `C:\Users\<who>`, `/home/<who>`, vault directory names that identify personal content, emails, or the git author string; cbm project names that embed a machine path get abbreviated. The profile needs enough map to resume analysis — not enough to identify the machine.
4. **Pre-write repo visibility check.** `gh repo view --json isPrivate -q .isPrivate` (or ask). `private=false` → rules 1-3 apply with zero exceptions.
5. **Audit after merge, not after write.** A profile committed on a branch then merged reaches every tag on the merge chain. When it lands anywhere reachable from a published tag, treat it as disclosed: remove from HEAD, then report to the user that tag/release history requires a deliberate decision (bump-and-continue vs. history rewrite + support ticket) — do not silently force-push a published tag.

**When a profile is found:** read it before Step 0b-multi and before any `CB-FE` / `CB-ASYNC` verdict, and take repo lists, entry points, chain shapes and vocabulary from it instead of guessing. Profile data is *evidence about the project*, still subject to the locator rules below — it tells you where to look, not what the code does today.

**Profile assertions decay — re-verify the ones that carry weight.** A profile records what was true when it was written; nothing updates it automatically. Three assertion types must be checked before you cite them, and the check is cheap:

| Profile says | Verify with | Mismatch means |
|---|---|---|
| "only N callers, both tests" / "entry is usable" | `trace_path(direction="inbound")` | the entry has since been wired to production code — the old conclusion no longer holds |
| "the symbol is called `X`" | `search_graph(name_pattern=".*X.*")` | vocabulary drift, or a structural implementation with no shared identifier |
| "repo A depends on repo B" | §0b-multi `cross_repo` + Workflow 5 | the dependency may be package-level and therefore invisible to the graph |

Measured failure: a profile recorded a maintenance entry as *"only 2 callers, both tests"*; `trace_path` returned **3 callers, all production** (`handleAdminPersonas`, `createChatServer`, `main`). The profile's own "known failures" section had correctly diagnosed the original defect — the conclusion then outlived the fix. Emit `profile: stale — <what>` and correct the profile in the same run; do not carry the stale claim into the report as if it were current.

**Prune gate:** before citing any row, run the four checks in `references/impact-profile-template.md` — referenced path still exists, no contradiction between rows or profiles, known failures re-verified if older than 30 days, and one canonical profile per product. A profile is assumed stale until cheaply checked; content policy is the same file: membership, stable topology/vocabulary, verified known failures only.

**When no profile exists:** run discovery live (Step 0b-multi `ls`, `list_projects`, `get_architecture` entry points/routes, `search_code` for event/queue/workflow registration points). A missing profile does NOT block the analysis and creates **no write-back obligation** — see the opt-in gate in `persistence.md`. Never bake discovered business names into SKILL.md — that is exactly what turns a shared, reusable skill into one project's private script.

**First-contact rule (opt-in):** if the ancestor walk finds nothing and the workspace scan finds two or more sibling repos in the same flow, this run is a good *candidate* for a profile: the discovery work is already paid for. Offer it in the report as `profile: write-back offered — <path>` and write only when the user asks or criterion 2 in `persistence.md` holds. A one-off analysis may legitimately skip.

**Anti-deferral clause (only once a write is due).** A cross-repo analysis that ends with "worth creating a profile later" has not made a decision. If a write is due, write the file (or emit the `PROFILE-UPDATE → <path>` block) in the same run — do not defer a due write. If no write is due, report `profile: absent — write-back skipped (no durable topology need)` and stop; that is a valid outcome, not a failure.

**Profile state line is not optional even when the answer feels conversational.** If the run performed any structural query, the report's first line must carry the `profile:` state. Stating state forces an explicit decision; writing the file does not follow automatically.

`profile: found @ <path> — unchanged/updated` | `profile: absent — write-back skipped (no durable topology need)` | `profile: stale — <what no longer matches>`

**Gap ledger (grows the profile).** Every time the analysis needed a fact the profile lacked — an entry point, a dispatch hop, a generated-code directory, a domain term, a consumer — append it to the report's `profile gaps` list (or to template §8 Open unknowns when writing back). A gap that recurs across sessions is the strongest possible signal that the profile is under-specified; a gap that turns out resolved is deleted, not accumulated.
