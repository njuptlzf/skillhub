#!/usr/bin/env bash
# diag-bundle.sh — Kubernetes node diagnostic bundle entry point.
#
# Structure (three-layer rule, see reference/important-rules.md):
#   baseline  : diag-core.sh (primitives: kubelet, host, CNI/service state) + diag-etcd.sh
#               (deployment-agnostic fact discovery)  — ALWAYS run, assume nothing.
#   optional  : installer/runtime-specific INCREMENTS — run only when detected; they add
#               installer-conventional paths/logs on top of the baseline, never replace it.
#   lib       : scripts/lib/diag-lib.sh — primitives + discoverers shared by all modules and by
#               dynamically generated collectors (rule §16).
#
# Kubernetes can be installed many ways (kubeadm, k3s, rke2, kubespray, managed, custom); the
# detection below only decides WHICH INCREMENT to add. An unknown deployment still gets the full
# baseline — never a reduced bundle.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MODULES_DIR="$SCRIPT_DIR/modules"
SINCE="${1:-8 hours ago}"
UNTIL="${2:-now}"
HOSTNAME_SHORT=$(hostname)
TS=$(date +%Y%m%d-%H%M%S)
OUTDIR="/tmp/node-diag-${HOSTNAME_SHORT}-${TS}"
TARBALL="/tmp/node-diag-${HOSTNAME_SHORT}-${TS}.tar.gz"
export OUTDIR SINCE UNTIL

# INSPECT_ALL=1 forces every increment (inspection mode, unknown cluster)
INSPECT_ALL="${INSPECT_ALL:-0}"

mkdir -p "$OUTDIR"
. "$SCRIPT_DIR/lib/diag-lib.sh"

# ---- preflight (non-fatal; recorded so an empty bundle explains itself) -----------------------
{
    echo "preflight $(date -Iseconds) host=$(hostname) uid=$(id -u)"
    for c in journalctl crictl systemctl dmesg kubectl; do
        printf '%-12s %s\n' "$c:" "$(command -v "$c" 2>/dev/null || echo MISSING)"
    done
    KCFG="${KUBECONFIG:-$HOME/.kube/config}"
    echo "kubeconfig=$KCFG $( [ -r "$KCFG" ] && echo readable || echo NOT-READABLE )"
    echo "kernel=$(uname -r) cgroup=$(stat -fc %T /sys/fs/cgroup 2>/dev/null)"
} > "$OUTDIR/00-preflight.txt" 2>&1
echo "=== Preflight ==="
cat "$OUTDIR/00-preflight.txt"
echo ""

echo "=== K8s diagnostic bundle ==="
echo "Node: $HOSTNAME_SHORT"
echo "Window: $SINCE ~ $UNTIL"
echo "Output: $OUTDIR"
echo ""

run_module() {
    local module="$1" name="$2"
    if [ -f "$MODULES_DIR/$module" ]; then
        echo "=== Running: $name ==="
        bash "$MODULES_DIR/$module" "$OUTDIR" "$SINCE" "$UNTIL" || echo "  -> $name completed with warnings"
    else
        echo "  -> module $module not found, skipping $name"
    fi
}

# ---- baseline (always) -------------------------------------------------------------------------
run_module "diag-core.sh" "core"
run_module "diag-etcd.sh" "etcd"

# ---- optional increments (detected; INSPECT_ALL forces all) -------------------------------------
RUNTIME="$(detect_container_runtime)"
DEPLOYMENT="$(detect_deployment)"
echo ""
echo "=== Detected: runtime=$RUNTIME deployment=$DEPLOYMENT ==="

if [ "$RUNTIME" = "containerd" ] || [ "$RUNTIME" = "unknown" ] || [ "$INSPECT_ALL" = "1" ]; then
    run_module "diag-containerd.sh" "containerd (increment)"
fi
if [ "$RUNTIME" = "docker" ] || command -v cri-dockerd &>/dev/null || [ "$INSPECT_ALL" = "1" ]; then
    run_module "diag-docker.sh" "docker (increment)"
fi
if [ "$DEPLOYMENT" = "kubeadm" ] || [ "$INSPECT_ALL" = "1" ]; then
    run_module "diag-kubeadm-controlplane.sh" "kubeadm-controlplane (increment)"
fi
if [ "$DEPLOYMENT" = "k3s" ] || [ "$INSPECT_ALL" = "1" ]; then
    run_module "diag-k3s.sh" "k3s (increment)"
fi

# ---- inspection-only cluster inventory ---------------------------------------------------------
if [ "$INSPECT_ALL" = "1" ]; then
    echo ""
    echo "=== Inspection mode: collecting cluster-wide inventory ==="
    if command -v kubectl &>/dev/null; then
        KUBECTL_OK=0
        if timeout 5 kubectl get --raw='/healthz' --request-timeout=3s >/dev/null 2>&1; then
            KUBECTL_OK=1
        fi
        if [ "$KUBECTL_OK" -eq 1 ]; then
            {
                echo "### command: kubectl get nodes -o wide"; echo "### $(date -Iseconds)"; echo "---"
                kubectl get nodes -o wide --request-timeout=15s 2>&1
                echo ""; echo "### command: kubectl get pods -A"; echo "---"
                kubectl get pods -A --request-timeout=15s 2>&1
                echo ""; echo "### command: kubectl get events -A --sort-by=.lastTimestamp (full event window, untruncated)"; echo "---"
                kubectl get events -A --sort-by=.lastTimestamp --request-timeout=15s 2>&1
            } > "$OUTDIR/26-kubectl-cluster-inventory.txt" || true
        fi
    fi
fi

# ---- package -----------------------------------------------------------------------------------
echo ""
echo "=== Collected files ==="
ls -R "$OUTDIR" | head -200

# ---- self-check: manifest + bundle-level validity gate ----------------------------------------
[ -f "$OUTDIR/00-items.tsv" ] || : > "$OUTDIR/00-items.tsv"
ITEMS=$(wc -l < "$OUTDIR/00-items.tsv" | tr -d ' ')
OKN=$(awk -F'\t' '$2=="ok"' "$OUTDIR/00-items.tsv" | wc -l | tr -d ' ')
GAPS=$(( ITEMS - OKN ))
{
    echo "diag-bundle manifest | host=$(hostname) | $(date -Iseconds) | window: $SINCE ~ $UNTIL"
    echo "items=$ITEMS ok=$OKN gaps=$GAPS"
    echo ""
    printf '%-40s %-8s %-4s %-7s %-5s %s\n' file status rc bytes secs description
    awk -F'\t' '{printf "%-40s %-8s %-4s %-7s %-5s %s\n", $1, $2, $3, $4, $5, $6}' "$OUTDIR/00-items.tsv"
} > "$OUTDIR/00-manifest.txt"
echo ""
echo "=== COLLECTED: $OKN/$ITEMS items produced content (gaps: $GAPS; see 00-manifest.txt) ==="
awk -F'\t' '$2!="ok" {print "  gap: " $1 "  status=" $2 "  rc=" $3}' "$OUTDIR/00-items.tsv"
if [ "$OKN" -eq 0 ]; then
    echo "BUNDLE INVALID: no item produced content — the collector did not run."
    echo "Send 00-preflight.txt instead; it names the cause (missing tool / not root / no permission)."
    echo "Do NOT send this bundle."
    exit 2
fi

echo ""
echo "=== Packaging ==="
tar -czf "$TARBALL" -C "$(dirname "$OUTDIR")" "$(basename "$OUTDIR")"
echo ""
echo "Diagnostic bundle ready: $TARBALL"
ls -lh "$TARBALL"
SIZE_MB=$(du -m "$TARBALL" 2>/dev/null | awk '{print $1}')
if [ "${SIZE_MB:-0}" -gt 300 ]; then
    echo ""
    echo "WARNING: bundle is ${SIZE_MB} MB. Send it through a secure transfer path;"
    echo "         for a narrow question a shorter log window (first argument) is usually enough."
fi
echo ""
echo "Send this file for analysis."
