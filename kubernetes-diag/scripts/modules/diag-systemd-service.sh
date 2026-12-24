#!/usr/bin/env bash
# diag-systemd-service.sh — systemd service deep-dive (fuzzy match)
set -uo pipefail

usage() {
    echo "usage: $0 <pattern> [outdir] [since] [until]"
    echo "  pattern: fuzzy service name match (e.g. 'kubelet', 'containerd', 'haproxy')"
    echo ""
    echo "output: <outdir>/systemd-services/<name>/"
    exit 1
}

PATTERN="${1:-}"
OUTDIR="${2:-/tmp/kubernetes-diag}"
SINCE="${3:-${SINCE:-8 hours ago}}"
UNTIL="${4:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL

[ -z "$PATTERN" ] && usage

TS=$(date +%Y%m%d-%H%M%S)
SERVICEDIR="$OUTDIR/systemd-services"
mkdir -p "$SERVICEDIR"
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"

# Collect one unit into its own directory (run() writes under $OUTDIR, so switch per item).
run_into() {
    local dir="$1" desc="$2" fname="$3"; shift 3
    ( OUTDIR="$dir" run "$desc" "$fname" "$@" )
}

echo "[systemd] finding services matching '${PATTERN}'"

# List all systemd services matching pattern
MATCHED_UNITS=$(systemctl list-units --type=service --all --no-pager --no-legend 2>/dev/null | grep -i -- "$PATTERN" | awk '{ for (i=1; i<=NF; i++) if ($i ~ /\.service$/) { print $i; break } }' || true)

if [ -z "$MATCHED_UNITS" ]; then
    echo "[systemd] no services matching '${PATTERN}'"
    exit 0
fi

echo "[systemd] matched units:"
echo "$MATCHED_UNITS"

collect_one() {
    local unit="$1"
    local unit_dir="$SERVICEDIR/$(echo "$unit" | tr '/' '_')"
    mkdir -p "$unit_dir"

    echo "[systemd] collecting: $unit"

    run_into "$unit_dir" "$unit status" "status.txt" "systemctl status '$unit' -l --no-pager"
    run_into "$unit_dir" "$unit show" "show.txt" "systemctl show '$unit'"
    run_into "$unit_dir" "$unit journal" "journal.log" "journalctl -u '$unit' --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager"
    run_into "$unit_dir" "$unit journal grep index (severity + unit lifecycle, -C2; index only, full in journal.log)" "journal-grep.log" "journalctl -u '$unit' --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager | grep -iE -C2 --color=never 'error|warn|fail|fatal|timeout|timed out|deadline|exception|panic|oom|out of memory|killed|segfault|refused|reset|denied|unreachable|unhealthy|systemd\[[0-9]+\]: (stopping|stopped|starting|started)' || true"

    # Try to get the binary path and version
    local exec_path
    exec_path=$(systemctl show "$unit" -p ExecStart 2>/dev/null | sed 's/^ExecStart={ path=//;s/;.*//;s/ .*//' 2>/dev/null || true)
    if [ -n "$exec_path" ] && [ -x "$exec_path" ]; then
        run_into "$unit_dir" "$unit binary version" "version.txt" "$exec_path --version 2>&1 || true"
    fi
}

while IFS= read -r unit; do
    [ -n "$unit" ] && collect_one "$unit"
done <<< "$MATCHED_UNITS"

echo "[systemd] done"
