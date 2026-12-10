# Deferred tool resolution — not unavailable

触发：直接调用某个 MCP tool 失败、ToolSearch 用泛化关键词没有返回目标工具、或者不确定当前会话该用哪个实例。此时**不要**下结论“MCP 不可用”，也不要降级到 Grep/Read。

## 原则

A tool that is not directly callable is **not** an absent tool. In this harness, MCP tools may be **deferred**: the schema must be loaded first, then the tool is invoked through the deferred executor. The three common false negatives are:

1. **Direct call fails** with "tool not found / not available" — often the schema was never loaded.
2. **Generic ToolSearch query returns nothing** — query mismatch, not absence. "index status" may not match; the exact tool name will.
3. **A mounted tool list is empty** — wrong entry point, disabled connector, or cache-dir conflict; not necessarily an outage.

## Gate

1. **Name the capability**, not the tool: list projects, index status, symbol lookup, call-graph traversal, source extraction, text search.
2. **Resolve by exact name first**: `mcp__<server>__<tool>` from the capability index (e.g. `mcp__cbm-win__list_projects`, `mcp__cbm-win__index_status`, `mcp__cbm-win__search_graph`, `mcp__cbm-win__trace_path`, `mcp__cbm-win__get_code_snippet`, `mcp__cbm-win__search_code`).
3. **Search by capability verbs with a broad top_k** when the exact name is unknown (`list projects`, `index status`, `trace path`, `call graph`, `symbol lookup`). Do not use one narrow phrase and treat zero hits as absence.
4. **Load the schema via ToolSearch, then invoke** through the deferred executor.
5. **A load request is unconfirmed until the first real call succeeds.** Discovery output listing a tool as a "next step candidate" is not proof the schema was pinned: some hosts cap the number of schemas they load per request and fail silently — and the discovery result itself warns "a match is not a loading guarantee". The symptom is the same "tool not registered / not available" as (1), which makes it easy to misread as absence. Recovery is keyed to the observed call failure, never to a fixed request size: re-query with a more precise capability phrase and a smaller result count, then retry the actual call; agents that bulk-load schemas never hit this and the rule simply never triggers for them. Only after a narrowly targeted retry still fails may the case be escalated per (6)/(7) — a failed load request alone is never an outage verdict.
6. **First successful call must be a real operation on the target** — `list_projects` or `index_status`, not a health guess.
7. **Only these are an outage**: timeout, refused connection, or an empty mounted tool list **after** schema resolution. A cache-dir lock or "active account daemon uses a different cache directory" is a configuration conflict; the index is still on disk.
8. **If still unresolved**, state exactly which step failed (entry point, schema load, or invocation) and stop. Do not substitute grep/read for in-scope targets and label the result graph-backed.

## Instance selection

- Windows workspace → the `cbm-win` instance; WSL workspace → the `cbm-wsl` instance. Never mix within one run.
- Resolve by argument shape / workspace path, not by a remembered server name.
- The same pattern applies to other deferred MCP families (context-mode, browser, etc.): direct-call failure ≠ unavailable; load schema, then invoke.

## Reporting

When a substitution was necessary, say which one: `entry point: cbm-win via ToolSearch exact schema` / `tool: index_status (substituted for list_projects)`. A graph-backed claim without a real cbm call is a category error.
