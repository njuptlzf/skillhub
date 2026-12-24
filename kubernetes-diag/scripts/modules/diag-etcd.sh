#!/usr/bin/env bash
# diag-etcd.sh — etcd collector, deployment-agnostic.
#
# Kubernetes can be installed many ways and etcd may run locally, in a dedicated node pool, or
# as an external cluster; data dirs, listen URLs and TLS paths are configurable. This collector
# assumes NOTHING about layout. Discovery chain (all facts, no enumeration):
#   1. local etcd process     -> endpoint / data-dir / TLS from --flags, then ETCD_* env
#   2. no local etcd process  -> local apiserver --etcd-servers (+ TLS flags):
#        loopback endpoint    -> etcd on this node but hidden (container) -> crictl exec etcdctl
#        non-loopback         -> REMOTE etcd cluster -> read-only probe, labelled REMOTE
#   3. neither                -> node runs neither etcd nor apiserver; report as such
# Read-only throughout. Every derived value is echoed with its source.
set -uo pipefail
OUTDIR="${1:?usage: $0 <outdir> [since] [until]}"
SINCE="${2:-${SINCE:-8 hours ago}}"
UNTIL="${3:-${UNTIL:-now}}"
export OUTDIR SINCE UNTIL
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
mkdir -p "$OUTDIR"

ETCD_PIDS="$(pids_of_exe etcd)"
[ -z "$ETCD_PIDS" ] && ETCD_PIDS="$(host_pid_of_container etcd)"
API_PIDS="$(pids_of_exe kube-apiserver)"
export ETCD_PIDS API_PIDS

# host_path <pid> <path> — when cert files live inside an etcd container's mount namespace and
# are not visible on the host, reach them via /proc/<pid>/root (for host-side etcdctl only).
host_path() {
    local pid="$1" path="$2"
    [ -z "$path" ] && return 0
    if [ -e "$path" ] || [ -z "$pid" ]; then
        printf '%s' "$path"
    elif [ -e "/proc/$pid/root$path" ]; then
        printf '/proc/%s/root%s' "$pid" "$path"
    else
        printf '%s' "$path"
    fi
}

# Read-only etcdctl probe, executed via run() under an outer timeout.
etcd_member_probe() {
    local EP='' CA='' CERT='' KEY='' SRC=none MODE=none pid TLS_PID=''
    local LOCAL_ETCD=0
    [ -n "${ETCD_PIDS:-}" ] && LOCAL_ETCD=1

    for pid in ${ETCD_PIDS:-}; do
        [ -z "$EP" ]   && EP="$(etcd_cfg "$pid" listen-client-urls)"
        [ -z "$CA" ]   && CA="$(etcd_cfg "$pid" trusted-ca-file)"
        [ -z "$CERT" ] && CERT="$(etcd_cfg "$pid" cert-file)"
        [ -z "$KEY" ]  && KEY="$(etcd_cfg "$pid" key-file)"
        [ -n "$EP" ] && { SRC='local etcd process (flag>env)'; TLS_PID="$pid"; }
    done
    if [ -z "$EP" ]; then
        for pid in ${API_PIDS:-}; do
            [ -z "$EP" ]   && EP="$(api_flag "$pid" etcd-servers)"
            [ -z "$CA" ]   && CA="$(api_flag "$pid" etcd-cafile)"
            [ -z "$CERT" ] && CERT="$(api_flag "$pid" etcd-certfile)"
            [ -z "$KEY" ]  && KEY="$(api_flag "$pid" etcd-keyfile)"
            [ -n "$EP" ] && SRC='apiserver --etcd-servers'
        done
    fi

    EP="$(split_first_url "$EP")"
    if [ -n "$EP" ]; then
        # MODE is where etcd RUNS, not whether the URL is loopback: a local etcd commonly
        # listens on its own node IP (non-loopback). REMOTE only when no local etcd exists.
        if [ "$LOCAL_ETCD" = 1 ] || is_loopback_url "$EP"; then MODE=local; else MODE=REMOTE; fi
    else
        echo '### no etcd endpoint discoverable: this node runs neither etcd nor apiserver (worker node?) or both are hidden; skip etcdctl'
        MODE=none
    fi

    echo "### endpoint: ${EP:-<none>}   [source: $SRC]   [mode: $MODE] (mode = where etcd runs; a local etcd may listen on the node IP)"
    echo "### CA:   ${CA:-<none>}"
    echo "### cert: ${CERT:-<none>}"
    echo "### key:  ${KEY:-<none>}"
    if [ "$MODE" = REMOTE ]; then
        echo '### REMOTE etcd cluster: data-dir and logs are NOT on this node; the probe below is read-only (member list / health / status)'
    fi
    [ "$MODE" = none ] && return 0

    # Host etcdctl needs host-visible TLS paths; crictl exec uses container-namespace paths.
    local HARGS="" CARGS=""
    local HCA HCERT HKEY
    HCA="$(host_path "$TLS_PID" "$CA")"
    HCERT="$(host_path "$TLS_PID" "$CERT")"
    HKEY="$(host_path "$TLS_PID" "$KEY")"
    [ -n "$HCA" ]   && HARGS="$HARGS --cacert=$HCA"
    [ -n "$HCERT" ] && HARGS="$HARGS --cert=$HCERT"
    [ -n "$HKEY" ]  && HARGS="$HARGS --key=$HKEY"
    [ -n "$CA" ]    && CARGS="$CARGS --cacert=$CA"
    [ -n "$CERT" ]  && CARGS="$CARGS --cert=$CERT"
    [ -n "$KEY" ]   && CARGS="$CARGS --key=$KEY"
    [ -z "$CA$CERT$KEY" ] && echo '### no TLS material discovered; if the cluster requires client TLS, etcdctl will fail below (see 20b-etcd-topology.txt)'

    local C ECID
    for C in 'member list -w table' 'endpoint health' 'endpoint status -w table'; do
        echo "--- etcdctl $C ---"
        if command -v etcdctl >/dev/null 2>&1; then
            timeout_wrap 20 etcdctl --endpoints="$EP" $HARGS $C 2>&1
        elif [ "$MODE" = local ] && command -v crictl >/dev/null 2>&1; then
            ECID="$(crictl ps -a --name etcd -q 2>/dev/null | head -n1)"
            if [ -n "$ECID" ]; then
                timeout_wrap 20 crictl exec "$ECID" etcdctl --endpoints="$EP" $CARGS $C 2>&1
            else
                echo 'etcdctl not on host and no etcd container found via crictl'
            fi
        else
            echo 'etcdctl not on host (remote mode cannot borrow a container client; or crictl is absent)'
        fi
    done
}
export -f host_path etcd_member_probe

run "etcd container log" "20-etcd-container.log" \
    "ECID=\$(crictl ps -a --name etcd -q 2>/dev/null | head -n1); if [ -n \"\${ECID:-}\" ]; then crictl logs --tail=5000 \"\$ECID\"; fi"

run "etcd topology discovery (local process | apiserver --etcd-servers | none)" "20b-etcd-topology.txt" \
    "echo '### local etcd processes:'; for pid in \${ETCD_PIDS:-}; do echo \"  pid \$pid exe=\$(readlink /proc/\$pid/exe 2>/dev/null) cwd=\$(readlink /proc/\$pid/cwd 2>/dev/null)\"; done; [ -z \"\${ETCD_PIDS:-}\" ] && echo '  (none visible)'; echo; echo '### local apiserver processes and their etcd wiring:'; for pid in \${API_PIDS:-}; do echo \"  pid \$pid exe=\$(readlink /proc/\$pid/exe 2>/dev/null)\"; for f in etcd-servers etcd-cafile etcd-certfile etcd-keyfile; do echo \"    --\$f = \$(api_flag \$pid \$f)\"; done; done; [ -z \"\${API_PIDS:-}\" ] && echo '  (none visible)'; echo; echo '### ETCD_* env of local etcd processes (config may be env-based):'; for pid in \${ETCD_PIDS:-}; do echo \"  --- pid \$pid ---\"; proc_env \$pid | grep '^ETCD_' | sed 's/^/    /' || echo '    (none)'; done; echo; echo '### effective local etcd settings (flag > env):'; for pid in \${ETCD_PIDS:-}; do for f in data-dir listen-client-urls advertise-client-urls cert-file key-file trusted-ca-file peer-cert-file peer-key-file peer-trusted-ca-file client-cert-auth; do echo \"  pid \$pid --\$f = \$(etcd_cfg \$pid \$f)\"; done; done"

run "etcd data dir size (effective --data-dir only; /var/lib ranked as context, no layout assumed)" "etcd-data-size.txt" \
    "DD=\"\"; for pid in \${ETCD_PIDS:-}; do DD=\$(etcd_cfg \$pid data-dir); [ -n \"\$DD\" ] && break; done; if [ -n \"\$DD\" ]; then echo \"### effective --data-dir: \$DD\"; if [ -d \"\$DD\" ]; then du -sh \"\$DD\" 2>/dev/null; ls -la \"\$DD/member\" 2>/dev/null || true; else echo '### not visible from the host mount namespace (etcd runs in a container); read the size inside the container or from its PVC'; fi; else echo '### no local etcd process: data-dir is not on this node (remote/external etcd) or the node is not an etcd node'; fi; echo; echo '### /var/lib top entries by size (context only; ownership must be confirmed from processes)'; du -sh /var/lib/* 2>/dev/null | sort -rh | head -15"

run "all listening TCP ports (host netns only; container-netns listeners are not visible here)" "etcd-ports.txt" \
    "echo '### host network namespace only; an etcd in a container netns will not appear even if it is listening'; ss -tlnp 2>/dev/null || netstat -tlnp 2>/dev/null || true"

run "etcdctl member list / health / status" "etcd-member-list.txt" "etcd_member_probe"

echo "[etcd] done"
