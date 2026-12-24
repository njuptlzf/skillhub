#!/usr/bin/env bash
# diag-core.sh — always-run node baseline collector (primitives only; no deployment assumptions).
# Also hosts the former kubelet and CNI/service-proxy collectors: they were pure primitives with
# no layout-specific logic, so they do not warrant separate modules.
set -uo pipefail
OUTDIR="${1:?usage: $0 <outdir> [since] [until]}"
SINCE="${2:-${SINCE:-8 hours ago}}"
UNTIL="${3:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
mkdir -p "$OUTDIR"

# ---- runtime summary ---------------------------------------------------------------------------
run "runtime summary (versions, cgroup fs, effective runtime; nothing assumed)" "00-runtime-summary.txt" \
    "echo node=\$(hostname); echo deployment_hint=\$(detect_deployment); echo runtime=\$(detect_container_runtime); echo cgroup_fs=\$(stat -fc %T /sys/fs/cgroup 2>/dev/null); echo '--- kubelet config dir (located from kubelet cmdline, not assumed) ---'; for pid in \$(pids_of_exe kubelet); do echo kubelet pid \$pid exe=\$(readlink /proc/\$pid/exe 2>/dev/null); for f in config kubeconfig root-dir; do echo \"  --\$f = \$(flag_value \$pid \$f)\"; done; done; KCFG=\$(for pid in \$(pids_of_exe kubelet); do flag_value \$pid config; done | head -1); [ -n \"\$KCFG\" ] && grep -i cgroupDriver \"\$KCFG\" 2>/dev/null; echo '--- versions ---'; containerd --version 2>/dev/null; runc --version 2>/dev/null | head -5; echo '--- effective runtime (full crictl info, unfiltered) ---'; crictl info 2>/dev/null || true"

# ---- kubelet (merged from diag-kubelet.sh) ------------------------------------------------------
run "kubelet logs" "01-kubelet.log" "journalctl -u kubelet --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager"
run "kubelet grep index (semantic severity + signal filter with 2-line context; navigation aid only, full log in 01-kubelet.log)" "01c-kubelet-grep.log" "journalctl -u kubelet --since '${SINCE}' --until '${UNTIL}' -o short-iso --no-pager | grep -iE -C2 --color=never 'error|warn|fail|fatal|panic|timeout|deadline|refused|reset by peer|unreachable|denied|evict|\boom\b|oom-kill|out of memory|killed|killpod|backoff|unhealthy|not ready|not responding|read-only|sandboxchanged|no ready sandbox|pleg|cgroup|x509|certificate|tls handshake|mountvolume|verifycontrollerattachedvolume|stale file handle' || true"
run "kubelet status" "02-kubelet-status.txt" "systemctl status kubelet -l --no-pager; echo '--- NRestarts ---'; systemctl show kubelet -p NRestarts -p ActiveEnterTimestamp -p ActiveState"

# ---- host baseline -----------------------------------------------------------------------------
run "hostnamectl" "09-hostnamectl.txt" "hostnamectl"
run "uptime" "08-uptime.txt" "uptime"
run "lscpu" "10-lscpu.txt" "LC_ALL=C lscpu"
run "free" "12-free.txt" "free -h"
run "df" "13-df.txt" "df -h"
run "du /var/lib top entries (ranked; no deployment layout assumed — confirm owners from processes)" "13b-du-var-lib.txt" \
    "du -sh /var/lib/* 2>/dev/null | sort -rh | head -20; echo '--- /var top entries ---'; du -sh /var/* 2>/dev/null | sort -rh | head -10"
run "vmstat 60s" "06-vmstat.txt" "vmstat 1 60"
run "mpstat" "07-mpstat.txt" "mpstat -P ALL 1 10"
run "iostat" "14-iostat.txt" "iostat -x 1 5"
run "dmesg" "11-dmesg.txt" "dmesg -T"
run "dmesg grep index (semantic kernel fault filter with 2-line context; navigation aid only, full buffer in 11-dmesg.txt)" "11b-dmesg-grep.txt" "dmesg -T | grep -iE -C2 --color=never 'error|warn|fail|fault|panic|oops|bug:|call trace|hung|lockup|blocked for more than|oom|killed process|read-only|remount|i/o error|buffer i/o|ext4-fs error|corrupt|timeout|timed out|hardware reset|xid |edac|machine check|segfault|nf_conntrack: table full' || true"
run "timedatectl" "15-timedatectl.txt" "timedatectl status"
run "chrony tracking" "16-chronyc-tracking.txt" "chronyc tracking"
run "chrony sources" "16b-chronyc-sources.txt" "chronyc sources -v"
run "ip link" "24-ip-link-stats.txt" "ip -s link"
run "ethtool drops" "24b-ethtool-stats.txt" "for i in \$(ls /sys/class/net | grep -v lo); do echo --- \"\$i\" ---; ethtool -S \"\$i\" 2>/dev/null | grep -iE 'drop|error|discard'; done"
run "crontabs" "25-crontabs.txt" "for u in root \$(logname 2>/dev/null); do echo '--- crontab -u '\$u' ---'; crontab -u \$u -l 2>/dev/null; done; echo '--- /etc/cron.d ---'; ls -la /etc/cron.d 2>/dev/null; cat /etc/cron.d/* 2>/dev/null"
run "systemd timers" "25b-systemd-timers.txt" "systemctl list-timers --all --no-pager"
run "package history" "25c-package-history.txt" \
    "echo '--- dpkg ---'; dpkg -l 2>/dev/null | grep -iE 'containerd|runc|kubelet|kubeadm|kubectl|docker' || true; echo '--- rpm ---'; rpm -qa 2>/dev/null | grep -iE 'containerd|runc|kubelet|kubeadm|kubectl|docker' || true; echo '--- apt logs ---'; zgrep -hiE 'containerd|runc|kubelet|kubeadm|kubectl|upgrade|install|remove|configure' /var/log/apt/history.log* /var/log/apt/term.log* /var/log/dpkg.log* 2>/dev/null | tail -300 || true; echo '--- containerd config timestamp ---'; ls -l --full-time /etc/containerd/config.toml /etc/containerd/conf.d 2>/dev/null || true"

# ---- CNI / service network (merged from diag-cni-service.sh) -----------------------------------
run "cni config (whatever is in /etc/cni/net.d; CNI plugin names are read from the files, not assumed)" "24c-cni-state.txt" \
    "echo '--- /etc/cni/net.d ---'; ls -la /etc/cni/net.d 2>/dev/null; for f in /etc/cni/net.d/*; do [ -e \"\$f\" ] || continue; echo \"--- \$f ---\"; cat \"\$f\" 2>/dev/null; done; echo '--- CNI match regex (derived from /etc/cni/net.d) ---'; cni_match_regex; echo '--- CNI-related processes (matched by derived regex or non-init netns) ---'; RE=\$(cni_match_regex); ps -eo pid,args 2>/dev/null | awk -v re=\"\$RE\" 'NR>1 && tolower(\$0) ~ tolower(re) && \$0 !~ /awk -v/ { print }'; lsns -t net -o NS,PID,PROG,COMMAND 2>/dev/null || true; echo '--- interfaces ---'; ip -o addr show 2>/dev/null"
run "service proxy state (full tables; ports and Service CIDR are read from the host, never assumed)" "24d-service-proxy-state.txt" \
    "echo '--- all listening TCP ports ---'; ss -tlnp 2>/dev/null || netstat -tlnp 2>/dev/null || true; echo '--- ipvs modules ---'; lsmod | grep -E '^ip_vs|^nf_conntrack|^br_netfilter' || true; echo '--- kube-ipvs0 ---'; ip addr show kube-ipvs0 2>/dev/null || true; echo '--- /proc/net/ip_vs ---'; cat /proc/net/ip_vs 2>/dev/null | head -120 || true; echo '--- iptables nat (full) ---'; iptables-save -t nat 2>/dev/null || true"
run "kube-proxy container log" "20-kube-proxy-container.log" \
    "KCID=\$(crictl ps -a --name kube-proxy -q 2>/dev/null | head -n1); if [ -n \"\${KCID:-}\" ]; then crictl logs --tail=3000 \"\$KCID\"; fi"
run "CNI plugin container logs (discovered from /etc/cni/net.d tokens + crictl ps -a; nothing assumed present)" "20-cni-containers.log" \
    "echo \"### CNI match regex (derived from /etc/cni/net.d + 'cni'): \$(cni_match_regex)\"; echo '### discovery basis: crictl ps -a (full list in 17-crictl-ps-a.txt / crictl ps -a)'; ROWS=\$(cni_container_ids); if [ -z \"\$ROWS\" ]; then echo '### No CNI container matched the derived regex; check full crictl ps -a before concluding CNI absent.'; else echo \"\$ROWS\" | while read -r CID REST; do [ -n \"\${CID:-}\" ] || continue; echo \"=== \$REST (cid=\$CID) ===\"; timeout 30 crictl logs --tail=3000 \"\$CID\" 2>&1; done; fi"

echo "[core] done"
