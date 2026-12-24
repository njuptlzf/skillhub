#!/usr/bin/env bash
# diag-containerd.sh — OPTIONAL INCREMENTAL collector: runs only when the container runtime is
# containerd (detected by the bundle entry point, or by the caller). Not a baseline; nothing here
# is required on nodes that use a different runtime.
set -uo pipefail
OUTDIR="${1:?usage: $0 <outdir> [since] [until]}"
SINCE="${2:-${SINCE:-8 hours ago}}"
UNTIL="${3:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
mkdir -p "$OUTDIR"

run "containerd logs" "03-containerd.log" "journalctl -u containerd --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager"
run "containerd grep index (semantic severity + signal filter with 2-line context; navigation aid only, full log in 03-containerd.log)" "03b-containerd-grep.log" "journalctl -u containerd --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager | grep -iE -C2 --color=never 'error|warn|fail|timeout|deadline|panic|fatal|exit_status|shim disconnected|oom|killed|signal terminated|cgroup|refused|reset|unhealthy|unavailable' || true"
run "containerd status" "04-containerd-status.txt" "systemctl status containerd -l --no-pager; echo '--- NRestarts ---'; systemctl show containerd -p NRestarts -p ActiveEnterTimestamp -p ActiveState"
run "containerd config dump (full effective config, unfiltered)" "19c-containerd-config-dump.txt" "containerd config dump 2>/dev/null"
run "crictl info" "19-crictl-info.txt" "crictl info"
run "crictl ps -a" "17-crictl-ps-a.txt" "crictl ps -a"
run "crictl pods" "17b-crictl-pods.txt" "crictl pods"
run "crictl stats" "18-crictl-stats.txt" "crictl stats -a"

echo "[containerd] done"
