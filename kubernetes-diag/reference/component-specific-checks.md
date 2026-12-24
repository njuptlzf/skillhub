# Component-Specific Checks

This file describes when and how to trigger deep-dive checks for components that are NOT universal across all Kubernetes deployments. These checks are NOT in the baseline collector set.

## Trigger rules

Component-specific checks are triggered when:

1. The user explicitly mentions the component name in Phase 0.2 or Phase 0.3.
2. Collected evidence shows the component is running and may be involved.
3. The analysis phase narrows the root cause to this component's domain.

Do NOT trigger these checks just because the component might exist. The default collector set already covers universal Kubernetes components.

## How to trigger

When a component meets trigger conditions, use the generic resource scripts:

```bash
bash diag-k8s-resource.sh <type> <pattern> [namespace]
bash diag-systemd-service.sh <pattern>
```

These scripts accept fuzzy patterns and do NOT require exact names or namespaces. `pattern` is the
SECOND argument and `namespace` the optional THIRD — omit `namespace` to search all namespaces.

## Example triggers

### User says "haproxy pod problems"

```bash
bash diag-k8s-resource.sh pod haproxy
bash diag-systemd-service.sh haproxy
```

Omitting the third argument searches all namespaces.

### User says "metallb speaker not working"

```bash
bash diag-k8s-resource.sh daemonset speaker metallb-system
bash diag-k8s-resource.sh pod speaker metallb-system
```

### User says "CoreDNS not resolving"

```bash
bash diag-k8s-resource.sh deployment coredns kube-system
bash diag-k8s-resource.sh service kube-dns kube-system
```

## Installer-specific components

Some installers add non-standard components (a local apiserver entrypoint proxy, an installer-specific CNI, a bundled load balancer). Their topology is installer knowledge, not Kubernetes knowledge — it does not belong in this skill. When evidence points to such a component (unknown listener on a non-standard port, an installer-named Pod), load the installer's own skill/docs for the design facts; use the generic scripts above only to collect. In reports, always label these findings as installer-specific.
