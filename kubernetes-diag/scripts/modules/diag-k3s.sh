#!/usr/bin/env bash
# diag-k3s.sh — OPTIONAL INCREMENTAL collector: runs only when k3s is detected. k3s is ONE way of
# installing Kubernetes; these paths are k3s's own conventions and apply to nothing else.
set -uo pipefail
OUTDIR="${1:?usage: $0 <outdir> [since] [until]}"
SINCE="${2:-${SINCE:-8 hours ago}}"
UNTIL="${3:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
mkdir -p "$OUTDIR"

run "k3s version" "28-k3s-version.txt" "k3s --version 2>/dev/null; k3s check-config 2>/dev/null || true"
run "k3s service status" "28b-k3s-status.txt" "systemctl status k3s -l --no-pager 2>/dev/null || true"
run "k3s-agent status" "28c-k3s-agent-status.txt" "systemctl status k3s-agent -l --no-pager 2>/dev/null || true"
run "k3s journal" "28d-k3s-journal.log" "journalctl -u k3s --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager 2>/dev/null || true"
run "k3s-agent journal" "28e-k3s-agent-journal.log" "journalctl -u k3s-agent --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager 2>/dev/null || true"
run "k3s config" "28f-k3s-config.txt" "cat /etc/rancher/k3s/config.yaml 2>/dev/null; cat /etc/rancher/k3s/registries.yaml 2>/dev/null || true"
run "k3s containerd config" "28g-k3s-containerd-config.txt" "cat /var/lib/rancher/k3s/agent/etc/containerd/config.toml 2>/dev/null || true"

echo "[k3s] done"
