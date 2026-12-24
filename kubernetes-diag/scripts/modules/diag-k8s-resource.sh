#!/usr/bin/env bash
# diag-k8s-resource.sh — K8s resource deep-dive (namespace optional, fuzzy match)
set -uo pipefail

usage() {
    echo "usage: $0 <resource-type> <pattern> [namespace]"
    echo "  resource-type: pod | deployment | daemonset | statefulset | service"
    echo "  pattern:       fuzzy name match (e.g. 'haproxy', 'coredns')"
    echo "  namespace:     optional, search all namespaces if omitted or empty"
    echo ""
    echo "output: ${OUTDIR:-/tmp/kubernetes-diag}/k8s-resources/<type>_<ns>_<name>/"
    exit 1
}

RESOURCE_TYPE="${1:-}"
PATTERN="${2:-}"
NAMESPACE="${3:-}"

[ -z "$RESOURCE_TYPE" ] && usage
[ -z "$PATTERN" ] && usage

OUTDIR="${OUTDIR:-/tmp/kubernetes-diag}"
TS=$(date +%Y%m%d-%H%M%S)
RESDIR="$OUTDIR/k8s-resources"
mkdir -p "$RESDIR"
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"; . "$LIB_DIR/diag-lib.sh"

# Collect one resource into its own directory (run() writes under $OUTDIR, so switch per item).
run_into() {
    local dir="$1" desc="$2" fname="$3"; shift 3
    ( OUTDIR="$dir" run "$desc" "$fname" "$@" )
}

# Find matching resources
find_resources() {
    local type="$1"; local pattern="$2"; local ns="$3"
    local scope=(-A)
    if [ -n "$ns" ]; then
        scope=(-n "$ns")
    fi
    # Always emit <type>/<namespace>/<name>: plain '-o name' drops the namespace even with -A,
    # which otherwise makes every cross-namespace match get queried in 'default'.
    timeout_wrap 20 kubectl get "$type" "${scope[@]}" --request-timeout=10s \
        -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\n"}{end}' 2>/dev/null \
        | sed "s#^#$type/#" | grep -i -- "$pattern" || true
}

echo "[k8s-resource] finding ${RESOURCE_TYPE} matching '${PATTERN}' (namespace=${NAMESPACE:-all})"

MATCHES=$(find_resources "$RESOURCE_TYPE" "$PATTERN" "$NAMESPACE")

if [ -z "$MATCHES" ]; then
    echo "[k8s-resource] no matching ${RESOURCE_TYPE} found for pattern '${PATTERN}'"
    exit 0
fi

echo "[k8s-resource] matched:"
echo "$MATCHES"

collect_one() {
    local full_name="$1"  # e.g. pod/kube-system/coredns-7d4b8c8d9-abcde or pod/haproxy-xyz
    local item_dir="$RESDIR/$(echo "$full_name" | tr '/' '_' | tr ':' '_')"
    mkdir -p "$item_dir"

    echo "[k8s-resource] collecting: $full_name"

    # Extract type, namespace, name from the kubectl output format
    local k_type="${full_name%%/*}"
    local rest="${full_name#*/}"
    local k_ns="" k_name=""

    # Handle formats: "type/name" (current ns) or "type/namespace/name" (cross ns with -A)
    if echo "$rest" | grep -q '/'; then
        k_ns="${rest%%/*}"
        k_name="${rest#*/}"
    else
        k_ns="${NAMESPACE:-default}"
        k_name="$rest"
    fi

    echo "  type=$k_type ns=$k_ns name=$k_name"

    # Resource yaml and describe
    run_into "$item_dir" "$k_name yaml" "${k_type}.yaml" "kubectl get $k_type -n '$k_ns' '$k_name' -o yaml --request-timeout=10s"
    run_into "$item_dir" "$k_name describe" "${k_type}-describe.txt" "kubectl describe $k_type -n '$k_ns' '$k_name' --request-timeout=10s"

    # Namespace events
    run_into "$item_dir" "$k_ns events" "events-$k_ns.txt" "kubectl get events -n '$k_ns' --sort-by=.lastTimestamp --request-timeout=10s"

    # Owner topology: walk up the ownerReferences chain
    local owner_kind="" owner_name=""
    owner_kind=$(timeout_wrap 15 kubectl get "$k_type" -n "$k_ns" "$k_name" --request-timeout=10s -o jsonpath='{.metadata.ownerReferences[0].kind}' 2>/dev/null || true)
    owner_name=$(timeout_wrap 15 kubectl get "$k_type" -n "$k_ns" "$k_name" --request-timeout=10s -o jsonpath='{.metadata.ownerReferences[0].name}' 2>/dev/null || true)

    if [ -n "$owner_kind" ] && [ -n "$owner_name" ]; then
        local lk="${owner_kind,,}"  # lowercase: deployment, replicaset, daemonset, statefulset, job
        echo "  owner: $owner_kind/$owner_name"
        run_into "$item_dir" "owner $owner_kind/$owner_name yaml" "owner-${owner_kind}-${owner_name}.yaml" \
            "kubectl get $lk -n '$k_ns' '$owner_name' -o yaml --request-timeout=10s"
        run_into "$item_dir" "owner $owner_kind/$owner_name describe" "owner-${owner_kind}-${owner_name}-describe.txt" \
            "kubectl describe $lk -n '$k_ns' '$owner_name' --request-timeout=10s"
    else
        echo "  no ownerReferences (static Pod or standalone resource)"
    fi

    # Service: match via pod labels if it's a Pod
    if [ "$k_type" = "pod" ] || [ "$k_type" = "pods" ]; then
        local pod_labels
        pod_labels=$(timeout_wrap 15 kubectl get pod -n "$k_ns" "$k_name" --request-timeout=10s -o jsonpath='{.metadata.labels}' 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); print(','.join(f'{k}={v}' for k,v in d.items()))" 2>/dev/null || true)
        if [ -n "$pod_labels" ]; then
            echo "  searching services matching labels: $pod_labels"
            local svc_match
            svc_match=$(timeout_wrap 15 kubectl get svc -A --selector="$pod_labels" --request-timeout=10s -o jsonpath='{range .items[*]}service/{.metadata.namespace}/{.metadata.name}{"\n"}{end}' 2>/dev/null || true)
            if [ -n "$svc_match" ]; then
                echo "[k8s-resource] found related services: $svc_match"
                for svc_full in $svc_match; do
                    local svc_ns svc_name
                    svc_ns=$(echo "$svc_full" | cut -d'/' -f2)
                    svc_name=$(echo "$svc_full" | cut -d'/' -f3)
                    run_into "$item_dir" "related svc $svc_name yaml" "service-${svc_ns}-${svc_name}.yaml" \
                        "kubectl get svc -n '$svc_ns' '$svc_name' -o yaml --request-timeout=10s"
                    run_into "$item_dir" "related svc $svc_name describe" "service-${svc_ns}-${svc_name}-describe.txt" \
                        "kubectl describe svc -n '$svc_ns' '$svc_name' --request-timeout=10s"
                done
            fi
        fi
    fi

    # Container logs for pods
    if [ "$k_type" = "pod" ] || [ "$k_type" = "pods" ]; then
        local container_names
        container_names=$(timeout_wrap 15 kubectl get pod -n "$k_ns" "$k_name" --request-timeout=10s -o jsonpath='{.spec.containers[*].name}' 2>/dev/null || true)
        local logs_dir="$item_dir/container-logs"
        mkdir -p "$logs_dir"
        for c in $container_names; do
            run_into "$logs_dir" "container $c logs" "${c}.log" "kubectl logs -n '$k_ns' '$k_name' -c '$c' --tail=5000 --request-timeout=10s 2>/dev/null || true"
            run_into "$logs_dir" "container $c previous logs" "${c}-previous.log" "kubectl logs -n '$k_ns' '$k_name' -c '$c' --previous --tail=5000 --request-timeout=10s 2>/dev/null || true"
        done
    fi
}

while IFS= read -r line; do
    [ -n "$line" ] && collect_one "$line"
done <<< "$MATCHES"

echo "[k8s-resource] done"