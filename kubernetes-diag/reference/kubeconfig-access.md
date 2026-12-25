# Kubeconfig access gate (API path)

Load this when the working path reaches the cluster through the Kubernetes API from this machine (kubectl), **before** the `/logs/` sweep in `node-log-channel.md`. Node-shell paths skip it. Resolve access to a working, authorized endpoint first; do not jump to SSH or offline bundles just because the kubeconfig looks broken.

A working kubeconfig makes the **API plane** live. It does not make the **host plane** available: journald, systemd, `crictl`, `containerd config dump` and the host filesystem still need a shell on each node. The four access postures are defined in `phase0-intake.md` Step 0.1b.

## Step 1 — where the kubeconfig comes from

Ask once, in this order:

1. **Default** — `$KUBECONFIG` if set, otherwise `~/.kube/config`.
2. **A path** the user provides.
3. **An uploaded file** (attachment or pasted YAML) — save it under the working directory and use that copy; never overwrite the uploaded original.

Do not guess silently. If a default kubeconfig exists but the user is talking about a customer cluster, confirm the context name and `server:` before using it.

## Step 2 — parse and inventory

```bash
KCFG=<path>
kubectl config view --kubeconfig "$KCFG" -o json \
  | jq '{current: ."current-context", contexts: [.contexts[].name], clusters: [.clusters[] | {name, server}]}'
```

- Unparseable → ask for a re-upload. Do not hand-edit blindly.
- Several contexts → ask which one; do not pick silently.
- No `current-context` → ask which context to switch to.

## Step 3 — loopback `server:` means the config was exported on the control plane

```bash
grep -nE '^\s*server:\s+https?://(localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0)' "$KCFG"
```

A hit means the file is unusable from this machine. Ask for one of: **master/control-plane IP**, **VIP / load-balancer address**, or **any API endpoint reachable from here**. Then rewrite the server address (keep the old port unless the user says otherwise; 6443 is the usual control-plane port):

```bash
kubectl config set-cluster <cluster-name> --server=https://<address>:6443 --kubeconfig "$KCFG"
```

Do not guess the address from DNS names in the file — ask. Do not replace a VIP with a single node unless the user confirms that node is a control-plane endpoint.

## Step 4 — TLS after rewriting the address

Rewriting the server usually breaks certificate verification: the API server certificate SANs rarely include the node IP.

1. Test: `kubectl --kubeconfig "$KCFG" --request-timeout=10s get --raw /version`
2. `x509: certificate is valid for ..., not <address>` (or `tls: failed to verify certificate`) → the certificate does not cover this address. Tell the user plainly, then choose:
   - **Default — adjusted copy.** Leave the original untouched, disable verification in a copy, use it explicitly:
     ```bash
     cp "$KCFG" "$KCFG.diag.yaml"
     kubectl config set-cluster <cluster-name> --insecure-skip-tls-verify=true --kubeconfig "$KCFG.diag.yaml"
     ```
   - **Edit the original** — only with the user's explicit confirmation, and write `$KCFG.bak` first.
   - **Prefer neither** when a correct endpoint or certificate is available: `insecure-skip-tls-verify: true` disables MITM protection. It is acceptable for read-only diagnosis against a trusted network, never a permanent fix.
3. If `insecure-skip-tls-verify: true` is already set, skip the rewrite and record it. If TLS succeeds without it, do not add it.
4. Record: config file in use, whether verification is disabled, and why.

## Step 5 — reachability

Classify the failure before asking anything:

| Symptom | Meaning | Next |
|---|---|---|
| `dial tcp ...: i/o timeout` | no route / firewall / wrong address | Step 5a |
| `connection refused` | route exists, nothing listening | confirm port, then Step 5a |
| `no such host` | DNS | try the IP form once, then Step 5a |
| `Unauthorized (401)` | token expired or wrong user | ask for a fresh token / re-login |
| `Forbidden (403)` | RBAC, not connectivity | see Step 6 |

### Step 5a — unreachable: the user decides, never a silent fallback

Ask which path to take:

- **Reachable endpoint / proxy** — a VIP, jump host, or `HTTPS_PROXY` the agent can use.
- **SSH/console to a master** — switch to the node-shell path and collect locally there.
- **Mode B (offline)** — generate the one-shot bundle for the customer to run.

State the choice and the evidence (`kubectl --request-timeout=10s version` output) in the report. Do not retry the same dead endpoint indefinitely.

## Step 6 — permissions

```bash
kubectl --kubeconfig "$KCFG" auth can-i get nodes
kubectl --kubeconfig "$KCFG" auth can-i get nodes/log
```

- `Forbidden` on `nodes/log` is a permission conclusion, not an empty log endpoint: the `/logs/` sweep in `node-log-channel.md` will not work. Say so, then use the node-shell path or mode B, or ask for the RBAC.
- `Forbidden` on `nodes` blocks horizontal comparison — state it as a gap; do not read it as healthy.

## Step 7 — hand off

Proceed only when `kubectl get nodes` succeeds and you know what is authorized. Record the access decision once, so later phases do not re-litigate it:

| channel | endpoint | config file | verification | known gaps |
|---|---|---|---|---|
| API via kubectl | `https://10.0.0.5:6443` | `~/.kube/config.diag.yaml` | `insecure-skip-tls-verify=true` (cert SAN lacks the IP) | `nodes/log` forbidden |
