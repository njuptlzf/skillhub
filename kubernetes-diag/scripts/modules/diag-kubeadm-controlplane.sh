#!/usr/bin/env bash
# diag-kubeadm-controlplane.sh — OPTIONAL INCREMENTAL collector: runs only when a kubeadm-style
# control plane is detected (/etc/kubernetes/manifests or kubelet.conf present). kubeadm is ONE
# way of installing Kubernetes; nothing here applies to clusters installed otherwise, and the
# generic etcd collector already derives etcd facts without these paths.
set -uo pipefail
OUTDIR="${1:?usage: $0 <outdir> [since] [until]}"
SINCE="${2:-${SINCE:-8 hours ago}}"
UNTIL="${3:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
mkdir -p "$OUTDIR"

run "static pod manifests" "27-static-pod-manifests.txt" "ls -la /etc/kubernetes/manifests 2>/dev/null; for f in /etc/kubernetes/manifests/*.yaml /etc/kubernetes/manifests/*.yml; do [ -e \"\$f\" ] || continue; echo \"--- \$f ---\"; cat \"\$f\" 2>/dev/null; done"
run "kubelet config (kubeadm default location)" "27b-kubelet-config.txt" "cat /var/lib/kubelet/config.yaml 2>/dev/null || true"
run "cert dates (every *.crt under /etc/kubernetes/pki, recursively; etcd certs are absent on external-etcd control planes)" "27c-cert-dates.txt" "if [ -d /etc/kubernetes/pki ]; then find /etc/kubernetes/pki -type f -name '*.crt' 2>/dev/null | while read -r f; do echo \"--- \$f ---\"; openssl x509 -in \"\$f\" -noout -dates -subject 2>/dev/null || true; done; else echo '/etc/kubernetes/pki not present'; fi"
run "kubeadm-config" "27d-kubeadm-config.txt" "kubectl --request-timeout=10s -n kube-system get cm kubeadm-config -o yaml 2>/dev/null || true; cat /etc/kubernetes/kubeadm-config.yaml 2>/dev/null || true"
run "all listening TCP ports (host netns only; container-netns listeners are not visible here)" "27e-listening-ports.txt" "ss -tlnp 2>/dev/null || netstat -tlnp 2>/dev/null || true"

echo "[kubeadm-cp] done"
