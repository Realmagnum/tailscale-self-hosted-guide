# Advanced Headscale & Tailscale: DevOps, Clusters, Observability & Scale

🌐 **English** · [Русская версия](ru/ADVANCED.md)

Track 3 of the guide: DevOps automation, Kubernetes and `tsnet` integrations, observability and compliance boundaries, and scaling to 250–1,000+ nodes. This track assumes you already have a working core deployment from [Headscale.md](Headscale.md).

---

## 1. Automation & Policy-as-Code

### 1.1 GitOps for `acl.hujson` & Policy `tests`

Editing `acl.hujson` directly on the hub does not scale beyond a few operators. Store `acl.hujson` in Git, require PR review, validate in CI, and reload on merge (`SIGHUP`).

Headscale `0.29.9` supports the `"tests"` block in HuJSON policies (`cmd/headscale/cli/policy.go`). `headscale policy check -f /etc/headscale/acl.hujson` evaluates `"tests"` against live users and nodes (or against the DB when stopped with `--bypass-grpc-and-access-database-directly`):

```jsonc
{
  "tagOwners": {"tag:srv": ["infra@"]},
  "groups": {"group:users": ["anna@"]},
  "grants": [
    {"src": ["group:users"], "dst": ["tag:srv"], "ip": ["tcp:443"]}
  ],
  "tests": [
    {"src": "anna@", "accept": ["tag:srv:443"], "deny": ["tag:srv:22"]}
  ]
}
```

Ready-to-use GitOps template and CI workflow: [examples/gitops-acl/](examples/gitops-acl/).

### 1.2 Zero-Touch Provisioning (`cloud-init`, `Ansible`, `Terraform`)

- **`cloud-init`:** install `tailscale` from `pkgs.tailscale.com` (`stable`) and join with a short-lived tagged `preauthkey` (`hs preauthkeys create --tags tag:srv --expiration 1h`).
- **`Ansible`:** use MagicDNS (`wiki-01.ts.example.com`) as `ansible_host` so Ansible manages servers behind CGNAT/NAT without public SSH ports.
- **`Terraform`:** manage `users`, `preauthkeys`, and route approvals declaratively via the community `headscale` Terraform provider.

Ready-to-use `cloud-init` and `Ansible` templates: [examples/provisioning/](examples/provisioning/).

---

## 2. Cluster & Application Integrations

### 2.1 Kubernetes + Headscale `0.29.x` (Without Tailscale SaaS Operator)

The official Tailscale Kubernetes Operator relies on Tailscale Cloud API OAuth clients (Headscale compatibility begins in `0.30.x` `/api/v2`). On `0.29.x`, use the official `tailscale/tailscale:stable` `containerboot` image with `TS_AUTHKEY`, `TS_KUBE_SECRET`, `TS_ROUTES`, and `TS_EXTRA_ARGS="--login-server=https://hs.example.com"`:

1. **Sidecar pattern:** run `tailscale` alongside the app container in a Pod; set `TS_KUBE_SECRET` (requires `get/create/update/patch` RBAC on `Secrets`) so restarts keep the same node identity.
2. **In-cluster `subnet-router`:** deploy a dedicated Pod with `TS_ROUTES` advertising Pod/Service CIDRs and the private `kube-apiserver` endpoint, keeping `:6443` off the public internet.

Ready-to-use `Deployment` + RBAC manifest: [examples/k8s-sidecar/](examples/k8s-sidecar/).

### 2.2 Embedded Tailscale in Go Services (`tsnet`)

For Go microservices, internal tools, or AI agents, `tailscale.com/tsnet` embeds a tailnet node directly in-process—no host `tailscaled`, no root, and per-service `grants`:

```go
srv := &tsnet.Server{
    Hostname:   "internal-api",
    ControlURL: "https://hs.example.com",
    AuthKey:    os.Getenv("TS_AUTHKEY"),
    Dir:        "/var/lib/internal-api-tsnet",
}
defer srv.Close()

ln, err := srv.Listen("tcp", ":8080")
// Note: srv.ListenTLS requires native ACME cert support (Headscale 0.30.x+);
// on 0.29.x terminate TLS via an internal proxy or ACME DNS-01.
```

### 2.3 Selective Egress Without Full `0.0.0.0/0` (Alternative to App Connectors)

Headscale does not have Tailscale's domain-based App Connectors. When users only need a corporate static IP for specific partner/bank APIs without routing video calls through the VPS:
1. **Targeted `/32` or `/24` routes:** advertise only the partner API IP ranges from a `subnet-router` VPS instead of `0.0.0.0/0`.
2. **Internal HTTP/SOCKS5 proxy:** bind Squid/Tinyproxy/Caddy `forwardproxy` strictly to `100.64.x.x:3128` on `tag:exit` and configure browser/app PAC rules for target domains only.

---

## 3. Observability, Audit & Compliance Boundaries

### 3.1 Prometheus Metrics & Alerts (`0.29.9`)

Headscale exposes Prometheus metrics on `metrics_listen_addr` (`:9090/metrics`). Key metrics verified in `headscale@v0.29.9` (`hscontrol/metrics.go`):

- `headscale_mapresponse_sent_total{status, type}` — netmap pushes to clients.
- `headscale_mapresponse_endpoint_updates_total{status}` — endpoint updates.
- `headscale_mapresponse_ended_total{reason}` — closed map sessions.
- `http_requests_total` & `http_request_duration_seconds` — HTTP/DERP API traffic.
- `process_cpu_seconds_total`, `go_goroutines`, `go_memstats_alloc_bytes` — hub resource pressure.
- Optional: `HEADSCALE_DEBUG_HIGH_CARDINALITY_METRICS=1` enables per-node `headscale_mapresponse_last_sent_seconds{type, id}` (avoid on large fleets).

Ready-to-use alert rules: [examples/observability/prometheus-alerts.yml](examples/observability/prometheus-alerts.yml).

### 3.2 Access Audit & Just-in-Time (JIT) Access

Headscale has no built-in Network Flow Logs or `tsrecorder`. Compensate by centralizing:
- OpenSSH logs (`sshd` user + key fingerprint),
- reverse-proxy access logs (with `trusted_proxies` real client IPs),
- host `nftables`/`iptables` connection logs on sensitive servers.

For **JIT access**, grant temporary `group:breakglass` membership or merge a time-bounded GitOps PR to `acl.hujson` with an automated revert.

### 3.3 Explicit Headscale Limitations & Compensating Controls (`0.29.9`)

- **No `Tailnet Lock`:** compromising Headscale compromises `netmap` and keys. Compensate with hub VPS hardening, MFA on SSH/IdP, and independent OpenSSH `ed25519` / SSH CA keys.
- **No `postures`, `srcPosture`, or `ipsets`** (`docs/ref/policy.md` in `v0.29.9`): enforce device compliance (disk encryption, EDR) via IdP Conditional Access (Entra ID / Okta / Keycloak + MDM) combined with short `node.expiry` / `oidc.expiry`.

---

## 4. Hard Networks & High Scale (250–1,000+ Nodes)

### 4.1 Overlapping Branch Subnets (`NETMAP` 1:1 NAT vs. `4via6`)

Headscale does not provide Tailscale SaaS's full `4via6` workflow for overlapping `192.168.1.0/24` / `10.0.0.0/24` LANs. Workarounds:
1. **Stateless 1:1 `NETMAP` on the branch `subnet-router`:** map colliding `192.168.1.0/24` to a unique virtual `/24` (`10.142.1.0/24`) and advertise `10.142.1.0/24`:
   ```bash
   sudo iptables -t nat -A PREROUTING -d 10.142.1.0/24 -j NETMAP --to 192.168.1.0/24
   sudo iptables -t nat -A POSTROUTING -s 192.168.1.0/24 -j NETMAP --to 10.142.1.0/24
   ```
2. **Local bastion / reverse proxy** inside the conflicting LAN for specific HTTP/SSH targets without subnet routing.

### 4.2 Control-Plane High Availability (SQLite + Litestream vs. PostgreSQL)

Per `headscale@v0.29.9` `config-example.yaml`, **PostgreSQL is officially discouraged** (kept for legacy reasons; SQLite WAL is the primary tested backend), and **active-active multi-master Headscale is not supported**.
- **Recommended HA:** **Active-Standby with SQLite + Litestream S3** (warm standby takes over via DNS/floating IP; existing WireGuard tunnels survive brief control-plane failover).
- **Legacy PostgreSQL (`0.29.9` keys):** `host`, `port`, `name`, `user`, `pass`, `max_open_conns`, `max_idle_conns`, `conn_max_idle_time_secs`, `ssl` — run strictly **Active-Standby** (e.g., `Keepalived` ensuring only one Headscale instance writes at a time).

### 4.3 Scaling to 500–1,000+ Nodes & Sharding

- **Avoid `autogroup:self` on large fleets:** `docs/ref/policy.md` (`v0.29.9`) warns that `autogroup:self` compiles per-node filter rules and degrades hub CPU; use explicit user/group rules instead.
- **Monitor `process_cpu_seconds_total` and `headscale_mapresponse_sent_total`:** as churning fleets pass ~250–500 nodes (or approach 1,000), shard independent regions/environments across separate Headscale instances (`hs-eu.example.com`, `hs-us.example.com`) or evaluate custom `Indexed Peer Map` patches (see [CASE_STUDIES.md](CASE_STUDIES.md)).
