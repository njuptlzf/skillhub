#!/usr/bin/env bash
# diag-lib.sh — shared primitives and fact-discoverers for kubernetes-diag collectors.
#
# Two layers live here, and ONLY these two:
#   Layer 1 (primitives):  run() output wrapper with timeout, "### command" echo, file sink.
#   Layer 2 (discoverers): functions that read FACTS from the host (processes, cmdlines, env)
#                          without assuming any installer layout (kubeadm/k3s/rke2/kubespray/
#                          managed/custom all differ; data dirs, ports and TLS paths are all
#                          configurable and must be derived, never enumerated).
#
# Anything that encodes an ANSWER about a specific environment (a port that "should" be
# listening, a path that "should" exist, a customer/product name) does not belong here.
#
# Usage from a collector module:
#   LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"
# Usage from a dynamically generated script (rule §16):
#   . /path/to/kubernetes-diag/scripts/lib/diag-lib.sh
#
# Required env when using run(): OUTDIR (output directory). Optional: SINCE, UNTIL,
# DIAG_TIMEOUT (per-call timeout in seconds, default 120; exported shell functions are visible).

# ---- Layer 1: primitives ----------------------------------------------------------------------

# Default time window (may be overridden by the caller before sourcing).
SINCE="${SINCE:-8 hours ago}"
UNTIL="${UNTIL:-now}"

# Keep collection at a low scheduler priority so a busy node stays responsive.
DIAG_NICE=""
command -v nice >/dev/null 2>&1 && DIAG_NICE="nice -n 10"

# run <description> <output-file-name> <command...>
# Executes the command with stdout+stderr captured to "$OUTDIR/<name>", bounded by a timeout,
# and records the exact command and timestamp in the file header so an offline analyst can audit it.
# Never fails the caller: collection errors are content, not control flow.
run() {
    local desc="$1" fname="$2"; shift 2
    [ -n "${OUTDIR:-}" ] || { echo "[diag-lib] OUTDIR not set; cannot write $fname" >&2; return 1; }
    mkdir -p "$OUTDIR"
    echo "[diag] $desc"
    local tsec="${DIAG_TIMEOUT:-${DIAG_CMD_TIMEOUT:-120}}" cmd="$*" rc=0 t0
    t0=$(date +%s)
    export OUTDIR SINCE UNTIL
    {
        echo "### $cmd"
        echo "### $(date -Iseconds)"
        echo "---"
        if command -v timeout >/dev/null 2>&1; then
            printf '%s\n' "$cmd" | $DIAG_NICE timeout --kill-after=5 "$tsec" bash || rc=$?
        else
            printf '%s\n' "$cmd" | $DIAG_NICE bash || rc=$?
        fi
        if [ "$rc" -ne 0 ]; then
            echo "### [diag-lib] command exited with status $rc (124 = timed out after ${tsec}s)"
        fi
    } > "$OUTDIR/$fname"
    local dur=$(( $(date +%s) - t0 )) bytes hdr body st=ok
    bytes=$(wc -c < "$OUTDIR/$fname" 2>/dev/null | tr -d ' ')
    hdr=$(head -n 3 "$OUTDIR/$fname" 2>/dev/null | wc -c | tr -d ' ')
    body=$(( ${bytes:-0} - ${hdr:-0} ))
    if [ "$rc" -eq 124 ]; then st=timeout
    elif [ "$rc" -eq 127 ]; then st=notfound
    elif [ "$rc" -ne 0 ]; then st=error
    elif [ "$body" -le 0 ]; then st=empty
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$fname" "$st" "$rc" "${bytes:-0}" "$dur" "$desc" >> "$OUTDIR/00-items.tsv"
    return 0
}

# timeout_wrap <seconds> <command...> — convenience for bounding a single long command.
timeout_wrap() {
    local secs="$1"; shift
    if command -v timeout >/dev/null 2>&1; then timeout --kill-after=5 "$secs" "$@"; else "$@"; fi
}

# ---- Layer 2: discoverers (facts only, no layout assumptions) ---------------------------------

# pids_of_exe <basename> — pids of processes whose executable basename matches (e.g. etcd, kube-apiserver).
# Prints one pid per line. Empty output means "no such process visible on this host".
pids_of_exe() {
    local p exe
    for p in /proc/[0-9]*; do
        exe="$(readlink "$p/exe" 2>/dev/null || true)"
        case "$exe" in */"$1") echo "${p#/proc/}" ;; esac
    done
}

# cmdline_args <pid> — NUL-separated cmdline as one arg per line.
cmdline_args() { tr '\0' '\n' < "/proc/$1/cmdline" 2>/dev/null; }

# proc_env <pid> — NUL-separated environment as one KEY=VALUE per line.
proc_env() { tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null; }

# flag_value <pid> <flag> — value of --<flag>=... or '--<flag> ...' on the process cmdline.
flag_value() {
    cmdline_args "$1" | awk -v f="--$2" '
        $0 == f { if ((getline v) > 0) print v; exit }
        substr($0, 1, length(f) + 1) == f "=" { print substr($0, length(f) + 2); exit }
    '
}

# env_value <pid> <NAME> — value of an environment variable.
env_value() { proc_env "$1" | sed -n "s/^$2=//p" | head -1; }

# etcd_cfg <pid> <key> — effective etcd setting. Precedence: --<key>= flag, then ETCD_<KEY> env.
# etcd accepts either form; env-only configuration is common for containerized etcd, so flags alone
# are not sufficient. key uses etcd flag spelling (data-dir, listen-client-urls, ...).
etcd_cfg() {
    local pid="$1" key="$2" v
    v="$(flag_value "$pid" "$key")"
    [ -n "$v" ] && { printf '%s' "$v"; return 0; }
    v="$(env_value "$pid" "ETCD_$(printf '%s' "$key" | tr 'a-z-' 'A-Z_')")"
    printf '%s' "$v"
}

# api_flag <pid> <flag> — value of a kube-apiserver --<flag>= (no env fallback; apiserver is flag-configured).
api_flag() { flag_value "$1" "$2"; }

# host_pid_of_container <name-substring> — host pid of the first container whose name matches,
# via crictl; prints nothing if crictl is absent or no container matches.
host_pid_of_container() {
    command -v crictl &>/dev/null || return 0
    local cid
    cid="$(crictl ps -a --name "$1" -q 2>/dev/null | head -n1)"
    [ -n "$cid" ] && crictl inspect "$cid" 2>/dev/null | sed -n 's/.*"pid": *\([0-9]*\).*/\1/p' | head -1
}

# first_nonempty <values...> — prints the first non-empty argument.
first_nonempty() { local v; for v in "$@"; do [ -n "$v" ] && { printf '%s' "$v"; return 0; }; done; }

# cni_plugin_tokens — candidate CNI plugin identity tokens read from FACTS in /etc/cni/net.d
# ("type" and "name" fields of *.conf / *.conflist). Generic meta/IPAM plugin types (bridge,
# portmap, host-local, ...) are excluded because they do not identify a node-level CNI agent.
cni_plugin_tokens() {
    local dir="${CNI_CONF_DIR:-/etc/cni/net.d}" f
    for f in "$dir"/*.conf "$dir"/*.conflist; do
        [ -r "$f" ] || continue
        grep -oE '"(type|name)"[[:space:]]*:[[:space:]]*"[^"]+"' "$f" 2>/dev/null | sed -E 's/.*:[[:space:]]*"([^"]+)"/\1/' || true
    done | tr 'A-Z' 'a-z' | sort -u | awk '
        length($0) < 4 { next }
        $0 ~ /^cni[0-9]+$/{ next }
        $0 ~ /^(bridge|loopback|host-local|portmap|bandwidth|firewall|tuning|vlan|macvlan|ipvlan|ptp|sbr|static|sample|noop)$/{ next }
        { print }
    '
}

# cni_match_regex — lowercase ERE derived from configured plugin tokens plus the generic string
# "cni" (catches multus/cni-plugin containers even when their conflist type is a meta-plugin).
cni_match_regex() {
    local tokens
    tokens="$(cni_plugin_tokens | paste -sd'|' - 2>/dev/null)"
    if [ -n "$tokens" ]; then printf 'cni|%s\n' "$tokens"; else printf 'cni\n'; fi
}

# cni_container_ids — container IDs from `crictl ps -a` (ALL containers, whatever their name) whose
# image, container name or pod name matches cni_match_regex. Prints one "CID label" row per line.
cni_container_ids() {
    command -v crictl >/dev/null 2>&1 || return 0
    local re
    re="$(cni_match_regex)"
    crictl ps -a 2>/dev/null | awk -v re="$re" '
        NR == 1 { next }
        NF > 1 {
            id = $1
            rest = tolower(substr($0, length(id) + 1))
            if (rest ~ re) print id " " substr($0, length(id) + 2, 180)
        }
    ' | awk '!seen[$1]++'
}

# split_first_url <url-list> — first URL from a comma/space separated list, trimmed.
split_first_url() { printf '%s' "$1" | tr ', ' '\n\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -v '^$' | head -1; }

# is_loopback_url <url> — success if the URL points at this host (127.0.0.1, localhost, 0.0.0.0, [::1]).
is_loopback_url() { case "$1" in *127.0.0.1*|*localhost*|*0.0.0.0*|*'\[::1\]'*) return 0;; *) return 1;; esac; }

# detect_container_runtime — prints containerd | docker | unknown (fact from the host, not an assumption).
detect_container_runtime() {
    if command -v crictl &>/dev/null && crictl info 2>/dev/null | grep -qi containerd; then echo containerd
    elif command -v docker &>/dev/null && docker info &>/dev/null 2>&1; then echo docker
    else echo unknown; fi
}

# detect_deployment — prints kubeadm | k3s | rke2 | unknown from observable facts only.
# Used to decide which OPTIONAL incremental collector to run; never used to skip baseline collection.
detect_deployment() {
    if [ -f /etc/kubernetes/manifests/kube-apiserver.yaml ] || [ -f /etc/kubernetes/kubelet.conf ]; then echo kubeadm
    elif [ -d /var/lib/rancher/k3s ] || command -v k3s &>/dev/null || systemctl is-active k3s &>/dev/null 2>&1; then echo k3s
    elif [ -d /var/lib/rancher/rke2 ] || command -v rke2 &>/dev/null; then echo rke2
    else echo unknown; fi
}

# Export functions so run()'s timeout-bounded child bash can call them (both by name and in $(...)).
export -f run timeout_wrap pids_of_exe cmdline_args proc_env flag_value env_value etcd_cfg api_flag \
    host_pid_of_container first_nonempty split_first_url is_loopback_url detect_container_runtime detect_deployment \
    cni_plugin_tokens cni_match_regex cni_container_ids
