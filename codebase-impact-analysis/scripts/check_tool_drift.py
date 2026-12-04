#!/usr/bin/env python3
"""Check the capability index in SKILL.md against a live MCP tools/list.

Why this exists: the skill deliberately does not mirror the tool catalogue, but the
"Current implementation" column still names tools as hints. Those names rot silently
when the server upgrades. This script turns that rot into a failing check instead of
a memory exercise.

Usage:
    python check_tool_drift.py --names search_graph,trace_path,...
    python check_tool_drift.py --from-file tools_list.json
    cat tools_list.json | python check_tool_drift.py
    python check_tool_drift.py --names ... --skill /path/to/SKILL.md

Exit codes:
    0  no promised tool is missing (extra live tools are fine — they are reported)
    1  drift: SKILL.md names a tool the server no longer exposes
    2  bad input (unreadable skill file / no tool names supplied)
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

TABLE_HEADING = "## Capability index"
IDENT = re.compile(r"`([a-z][a-z0-9_]{2,})`")


def expected_names(skill_path: pathlib.Path) -> tuple[set[str], str | None]:
    """Tool names mentioned in the capability index table, plus the verified marker."""
    text = skill_path.read_text(encoding="utf-8")
    if TABLE_HEADING not in text:
        raise SystemExit(f"error: '{TABLE_HEADING}' section not found in {skill_path}")
    section = text.split(TABLE_HEADING, 1)[1].split("\n## ", 1)[0]
    marker = re.search(r"`verified:\s*([^`]+)`", section)
    names: set[str] = set()
    for line in section.splitlines():
        if not line.startswith("|"):
            continue
        # the hint column is the last cell; rules prose lives outside the table
        cells = line.strip().strip("|").split("|")
        if len(cells) < 3:
            continue
        names.update(IDENT.findall(cells[-1]))
    return names, (marker.group(1).strip() if marker else None)


def live_names(payload: object) -> list[str]:
    """Accept an MCP tools/list envelope, a bare {"tools": [...]}, or a list of names."""
    node = payload
    for key in ("result", "data"):
        if isinstance(node, dict) and key in node:
            node = node[key]
    if isinstance(node, dict):
        node = node.get("tools", node)
    if isinstance(node, str):
        return [node]
    out: list[str] = []
    if isinstance(node, list):
        for item in node:
            if isinstance(item, str):
                out.append(item)
            elif isinstance(item, dict) and isinstance(item.get("name"), str):
                out.append(item["name"])
    return out


def strip_namespace(name: str) -> str:
    """mcp__<server>__search_graph -> search_graph; leaves bare names untouched."""
    return name.rsplit("__", 1)[-1] if "__" in name else name


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--skill", default=str(pathlib.Path(__file__).resolve().parent.parent / "SKILL.md"))
    ap.add_argument("--names", help="comma-separated live tool names")
    ap.add_argument("--from-file", help="JSON file with a tools/list result")
    ap.add_argument("--version", help="live server version, compared to the `verified:` marker")
    args = ap.parse_args()

    skill_path = pathlib.Path(args.skill)
    if not skill_path.is_file():
        print(f"error: SKILL.md not found at {skill_path}", file=sys.stderr)
        return 2

    expected, marker = expected_names(skill_path)

    raw: list[str] = []
    if args.names:
        raw = [n.strip() for n in args.names.split(",") if n.strip()]
    elif args.from_file:
        raw = live_names(json.loads(pathlib.Path(args.from_file).read_text(encoding="utf-8")))
    elif not sys.stdin.isatty():
        body = sys.stdin.read().strip()
        if body:
            try:
                raw = live_names(json.loads(body))
            except json.JSONDecodeError:
                raw = [n.strip() for n in body.split(",") if n.strip()]
    if not raw:
        print("error: no live tool names supplied (--names / --from-file / stdin)", file=sys.stderr)
        return 2

    live = {strip_namespace(n) for n in raw}
    missing = sorted(expected - live)
    unlisted = sorted(live - expected)

    print(f"skill    : {skill_path}")
    print(f"verified : {marker or '(no marker)'}" + (f"  |  live: {args.version}" if args.version else ""))
    print(f"expected : {len(expected)} hinted tool(s) in the capability index")
    print(f"live     : {len(live)} tool(s) exposed by the server")
    if args.version and marker and args.version != marker:
        print(f"           note: server version {args.version} != marker {marker} — re-verify the table")

    if unlisted:
        print(f"\nunlisted ({len(unlisted)}) — exposed but not hinted. Fine by design:")
        print("  these are extra implementations of an existing capability, or a new")
        print("  capability worth a row. Do not add a row per tool.")
        for n in unlisted:
            print(f"  + {n}")

    if missing:
        print(f"\nMISSING ({len(missing)}) — the table promises tools the server no longer has:")
        for n in missing:
            print(f"  - {n}")
        print("\nAction: the capability still needs covering — find the tool whose description")
        print("matches the Intent column, update the hint. Never leave a dead name in place.")
        print("\nA renamed tool is also spelled out in other skills that delegate to this one.")
        print("Grep them for every missing name (they carry no table of their own, so this")
        print("script cannot see them):")
        print(f"  grep -rn '{missing[0]}' ~/.workbuddy/skills/*/SKILL.md")
        return 1

    print("\nOK — every hinted tool exists on the live server.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
