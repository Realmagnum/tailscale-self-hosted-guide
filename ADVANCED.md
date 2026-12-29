# Advanced Headscale & Tailscale: DevOps, Clusters, Observability & Scale

🌐 **English** · [Русская версия](ru/ADVANCED.md)

Track 3 of the guide: DevOps automation, specialized topologies (Edge VPS, non-SNAT site-to-site, Kubernetes, `tsnet`), observability and compliance boundaries, HA/multi-tenancy/scaling (250–1,000+ nodes), and `0.30.x` upgrades. Assumes you already have a working core deployment from [Headscale.md](Headscale.md).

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
- **`Ansible`:** provision the hardened Headscale `0.29.9` hub on any Ubuntu/Debian VPS (`ansible-headscale-hub.yml`: Docker, Host Caddy, UFW, `fail2ban`, `journald`, `unattended-upgrades`, and encrypted `age` backups) and enroll clients over MagicDNS (`ansible-tailscale.yml`: `wiki-01.ts.example.com` as `ansible_host`) without public SSH ports.
- **`Terraform`:** manage `users`, `preauthkeys`, and route approvals declaratively via the community `headscale` Terraform provider.

Ready-to-use `cloud-init` and `Ansible` templates: [examples/provisioning/](examples/provisioning/).

---

## 2. Special Topologies & Integrations

### 2.1 Publishing Selected Services to the Internet (Edge VPS Pattern)

When self-hosted apps (`n8n`, `Nextcloud`, `Vaultwarden`, client portals) run behind CGNAT or an office NAT, you can publish only selected HTTPS endpoints via a small public **Edge VPS** (`tag:edge`) without opening any inbound ports on the office/homelab router or exposing its origin IP:

```text
Internet (HTTPS :443) ──► Edge VPS (Caddy, tag:edge) ══ WireGuard tailnet ══► Backend (tag:srv, 100.64.0.2:5678)
                            │                                                     (behind CGNAT/NAT,
                            └─ /admin/*, /webhook/* restricted to 100.64.0.0/10    zero inbound ports)
```

1. **Hub separation vs. co-location:** prefer a dedicated `edge-proxy` VPS separate from the Headscale hub. If co-located on the hub (all-in-one), **always** join the VPS with `--accept-dns=false` (omitting it causes a DNS loop on the hub) and never advertise routes or `exit-node` from it. Run Caddy on the host or with `network_mode: host` so it can reach `tailscale0` (`100.64.x.x`) directly.
2. **Least-privilege `grants` policy (`acl.hujson`):** grant `tag:edge` access **only** to the exact published app ports on `tag:srv` (never `tcp:22` or `*`). If the public VPS is compromised, the attacker cannot SSH into internal servers or reach other LAN/tailnet nodes:
   ```jsonc
   {
     "tagOwners": {
       "tag:edge": ["infra@"],
       "tag:app-n8n": ["infra@"]
     },
     "grants": [
       {
         "src": ["tag:edge"],
         "dst": ["tag:app-n8n"],
         "ip": ["tcp:5678"]
       }
     ]
   }
   ```
3. **Caddy config with tailnet-only path guard (`/etc/caddy/Caddyfile`):**
   ```caddyfile
   app.example.com {
       header {
           Strict-Transport-Security "max-age=31536000; includeSubDomains"
           X-Content-Type-Options "nosniff"
           Referrer-Policy "strict-origin-when-cross-origin"
           -Server
       }

       @tailnetOnly {
           path_regexp tailnet (?i)^/(admin|webhook)(/|$)
           not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
       }
       respond @tailnetOnly 403

       reverse_proxy 100.64.0.2:5678
   }
   ```
4. **Operational rules:**
   - Keep public service hostnames (`app.example.com`) separate from `ts.example.com` and internal-only `intra.example.com`.
   - Bind backend services on `tag:srv` to `100.64.0.2` (not `0.0.0.0`) when the local LAN is untrusted, and configure the app to trust `X-Forwarded-For` only from the edge VPS Tailscale IP.
   - `not remote_ip 100.64.0.0/10` works only when Caddy receives traffic directly (no CDN proxy in front) or after configuring `trusted_proxies` in Caddy.
   - **Admin access trap:** opening `https://app.example.com/admin/` over public DNS sends traffic through the internet, so Caddy sees your ISP IP and returns `403` even with Tailscale connected. To reach `@tailnetOnly` paths, either override `app.example.com → <edge-tailscale-ip>` in internal split-DNS or expose admin paths on `app.intra.example.com`. Ready-to-use template: [examples/edge-vps/Caddyfile](examples/edge-vps/Caddyfile).

### 2.2 High-Throughput & Non-SNAT Site-to-Site Subnet Routers

- **UDP GRO forwarding (Linux kernel ≥ 6.2):** on high-throughput gateways, enable UDP coalescing on the physical NIC (never on `tailscale0`) with `rx-gro-list off` to prevent silent packet drops across the TUN boundary:
  ```bash
  NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
  sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
  ```
  `ethtool` settings reset on reboot and `networkd-dispatcher` is often missing on minimal OS/LXCs — persist via `/etc/systemd/system/tailscale-ethtool.service` (`Type=oneshot`, `After=network-online.target`; template: [examples/systemd/tailscale-ethtool.service](examples/systemd/tailscale-ethtool.service)).
- **MTU / PMTUD in site-to-site:** `tailscale0` uses MTU `1280` vs. LAN `1500`. If an intermediate firewall drops ICMP `Fragmentation Needed`, small packets work while HTTPS/SSH stall. Enable TCP MSS clamping and persist it (`iptables-persistent` / `netfilter-persistent save`, or `nftables` `tcp flags syn tcp option maxseg size set rt mtu`):
  ```bash
  sudo iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ```
- **Asymmetric routing without SNAT (`--snat-subnet-routes=false`):** add static routes on the office's primary router for `100.64.0.0/10` and remote LANs pointing to the subnet router's LAN IP. On multi-homed Linux gateways, set loose RPF (`net.ipv4.conf.all.rp_filter = 2`) so return packets are not dropped.
- **High-availability `subnet-router` pairs:** deploy a second gateway in the same branch advertising `10.42.0.0/24` (with `--accept-routes=false` on both gateways). Headscale `0.29.9`'s built-in HA probing (`node.routes.ha`, 10s interval, 5s timeout) fails over automatically.

### 2.3 Overlapping Branch Subnets (`NETMAP` 1:1 NAT vs. `4via6`)

Headscale does not provide Tailscale SaaS's full `4via6` workflow for overlapping `192.168.1.0/24` / `10.0.0.0/24` LANs. Workarounds:
1. **Stateless 1:1 `NETMAP` on the branch `subnet-router`:** map colliding `192.168.1.0/24` to a unique virtual `/24` (`10.142.1.0/24`) and advertise `10.142.1.0/24`:
   ```bash
   sudo iptables -t nat -A PREROUTING -d 10.142.1.0/24 -j NETMAP --to 192.168.1.0/24
   sudo iptables -t nat -A POSTROUTING -s 192.168.1.0/24 -j NETMAP --to 10.142.1.0/24
   ```
2. **Local bastion / reverse proxy** inside the conflicting LAN for specific HTTP/SSH targets without subnet routing.

### 2.4 Selective Egress Without Full `0.0.0.0/0` (Alternative to App Connectors)

Headscale does not have Tailscale's domain-based App Connectors. When users only need a corporate static IP for specific partner/bank APIs without routing video calls through the VPS:
1. **Targeted `/32` or `/24` routes:** advertise only the partner API IP ranges from a `subnet-router` VPS instead of `0.0.0.0/0`.
2. **Internal HTTP/SOCKS5 proxy:** bind Squid/Tinyproxy/Caddy `forwardproxy` strictly to `100.64.x.x:3128` on `tag:exit` and configure browser/app PAC rules for target domains only.

### 2.5 Kubernetes + Headscale `0.29.x` (Without Tailscale SaaS Operator)

The official Tailscale Kubernetes Operator relies on Tailscale Cloud API OAuth clients (Headscale compatibility begins in `0.30.x` `/api/v2`). On `0.29.x`, use the official `tailscale/tailscale:stable` `containerboot` image with `TS_AUTHKEY`, `TS_KUBE_SECRET`, `TS_ROUTES`, and `TS_EXTRA_ARGS="--login-server=https://hs.example.com"`:

1. **Sidecar pattern:** run `tailscale` alongside the app container in a Pod; set `TS_KUBE_SECRET` (requires `get/create/update/patch` RBAC on `Secrets`) so restarts keep the same node identity.
2. **In-cluster `subnet-router`:** deploy a dedicated Pod with `TS_ROUTES` advertising Pod/Service CIDRs and the private `kube-apiserver` endpoint, keeping `:6443` off the public internet.

Ready-to-use `Deployment` + RBAC manifest: [examples/k8s-sidecar/](examples/k8s-sidecar/).

### 2.6 Embedded Tailscale in Go Services (`tsnet`)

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

- **No `Tailnet Lock`:** compromising Headscale compromises `netmap` and keys. Compensate with hub VPS hardening, MFA on SSH/IdP, and independent OpenSSH keys (ECDSA P-384 / existing Ed25519 / SSH CA) with hybrid PQ KEX.
- **No `postures`, `srcPosture`, or `ipsets`** (`docs/ref/policy.md` in `v0.29.9`): enforce device compliance (disk encryption, EDR) via IdP Conditional Access (Entra ID / Okta / Keycloak + MDM) combined with short `node.expiry` / `oidc.expiry`.

### 3.4 OpenSSH Hardening & Post-Quantum Crypto-Agility

- **Why it matters inside a Headscale tailnet:** Classic WireGuard (`Noise_IK` over X25519) does not provide post-quantum key exchange on its own, and Headscale `0.29.x` has no `Tailnet Lock` or PQ PSK distribution. Running OpenSSH with hybrid PQ KEX protects recorded admin sessions against *harvest now, decrypt later* (HNDL), while independent host/user keys or SSH CA protect against control-plane compromise.
- **Verified upstream state (Dec 2026):**
  - OpenSSH commit [`5b63da2`](https://github.com/openssh/openssh-portable/commit/5b63da24d393ec5f08ec4371e09b692fc86587a8) (2026-12-03, dev tree): switches default `ssh-keygen` key type from Ed25519 to ECDSA P-384 (~192-bit classical security; not PQ). No compromise of Ed25519 is proven—do **not** mass-revoke existing Ed25519 keys solely because of this commit.
  - Upstream OpenSSH `10.6p2` (stable): supports hybrid PQ signature `ssh-mldsa44-ed25519` (including CA).
  - OpenSSH commit [`fc6f265`](https://github.com/openssh/openssh-portable/commit/fc6f265302adcbf88c5b4273e9cc9f4e5f81ab94) (2026-12-05, dev tree): adds `ssh-mldsa87-p384` / `ssh-mldsa87-p384-cert` (not enabled by default; never deploy master/nightly OpenSSH builds in production).

| Profile | KEX | Host & User Signature | Operational Target |
|---|---|---|---|
| `P0` | Classical | Classical | Documented temporary exception only |
| `P1` | Hybrid PQ (`mlkem768x25519-sha256`, fallback `sntrup761x25519-sha512@openssh.com`) | Classical (`ssh-keygen -t ecdsa -b 384 -a 100` for new keys; existing Ed25519 kept) | Immediate baseline target |
| `P2` | Hybrid PQ | `ssh-mldsa44-ed25519` | After verifying stable packages on both sides, CA, and Go/Python/Node SSH libs |
| `P3` | Hybrid PQ | `ssh-mldsa87-p384` | Future target after mature stable release and ecosystem support |

- **Read-only audit & safe rollout:**
  1. Inventory local capabilities and effective server config (`ssh -V`, `ssh -Q kex`, `ssh -Q sig`, `sshd -t`, `sshd -T`, and `sshd -T -C user=...,host=...,addr=...` for `Match` blocks).
  2. Verify negotiated algorithms without multiplexing in an independent session:
     ```bash
     ssh -vv -o BatchMode=yes -o StrictHostKeyChecking=yes \
       -o ControlMaster=no -o ControlPath=none -o ConnectTimeout=10 user@host true
     ```
  3. Keep an out-of-band console and live session open, back up configs before edits, prefer FIDO2 hardware keys (`ed25519-sk` / `ecdsa-sk`) for hub admins, never use `StrictHostKeyChecking=no` / `UserKnownHostsFile=/dev/null`, never delete old keys before verifying new ones in an independent session, never auto-downgrade algorithms on failure, and extend crypto-agility audits to TLS/Caddy, `age` backups, and internal CAs.

> *Attribution:* The P0–P3 SSH/PQC audit workflow and agent rules are adapted for Headscale + Tailscale from *AI Agent SSH Security Standard v1.2* (2026-12-07) by Mikhail Malyshev ([@tsingular](https://t.me/tsingular)), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

---

## 4. Resilience, Multi-Tenancy & High Scale (250–1,000+ Nodes)

### 4.1 Continuous SQLite Replication (Litestream → S3) & Control-Plane HA

Per `headscale@v0.29.9` `config-example.yaml`, **PostgreSQL is officially discouraged** (kept for legacy reasons; SQLite WAL is the primary tested backend), and **active-active multi-master Headscale is not supported** (in-memory node/netmap state lives in one process).

- **Recommended HA (Active-Standby with Litestream → S3):** stream SQLite WAL continuously to 1–2 S3-compatible buckets for seconds/minutes RPO (template: [examples/backups/litestream.yml](examples/backups/litestream.yml)):
  ```yaml
  dbs:
    - path: /opt/headscale/data/db.sqlite
      replicas:
        - name: s3-primary
          type: s3
          bucket: headscale-backups
          path: headscale
          endpoint: https://s3.example.com
          region: us-east-1
          snapshot-interval: 1h
          retention: 24h
  ```
  Litestream replicates only `db.sqlite` and does **not** client-side encrypt WAL frames — enforce S3 SSE-KMS, public-access block, Object Lock/versioning, prefix-scoped IAM, and pass S3 keys via a `0600` `EnvironmentFile`. Back up `config.yaml`, `acl.hujson`, `noise_private.key`, and `derp_server_private.key` separately (encrypted with `age` or in a secrets manager).
- **Legacy PostgreSQL (`0.29.9` keys):** `host`, `port`, `name`, `user`, `pass`, `max_open_conns`, `max_idle_conns`, `conn_max_idle_time_secs`, `ssl` — run strictly **Active-Standby** (e.g., `Keepalived` ensuring only one Headscale instance writes at a time).

### 4.2 SPOF Removal & Standalone Multi-Region DERP (`derp.yaml`)

Eliminate single points of failure in order:
1. Second `dns-02` node in another location, both IPs in `dns.nameservers.split`.
2. Second `subnet-router` in critical branches.
3. Standalone `derper` in another region (`derp.paths`) or fallback public DERPs in `derp.urls`.

Custom regions in `/etc/headscale/derp.yaml` must use IDs `900–999`:

```yaml
regions:
  900:
    regionid: 900
    regioncode: east
    regionname: "Relay East"
    nodes:
      - name: 900a
        regionid: 900
        hostname: derp-east.example.com
        ipv4: 203.0.113.20
        canport80: true
        stunport: 3478
        derpport: 443
  901:
    regionid: 901
    regioncode: west
    regionname: "Relay West"
    nodes:
      - name: 901a
        regionid: 901
        hostname: derp-west.example.com
        ipv4: 203.0.113.21
        canport80: true
        stunport: 3478
        derpport: 443
```

Run `derper` with `-verify-client-url=https://hs.example.com/verify`. Set `-verify-client-url-fail-open=false` for strict security (deny relaying if Headscale is down); setting `true` turns the relay into an unauthenticated open relay during Headscale outages.

### 4.3 Scaling Limits, Bootstrapping Paradox & Sharding (500–1,000+ Nodes)

- **CPU & `netmap` scaling:** Headscale recalculates `netmap` on CPU on every topology change (SQLite WAL is not the bottleneck). One hub easily handles hundreds of static servers, while `~80+` frequently roaming laptops/phones noticeably increase hub CPU usage.
- **Avoid `autogroup:self` on large fleets:** `docs/ref/policy.md` (`v0.29.9`) warns that `autogroup:self` compiles per-node filter rules and degrades hub CPU; use explicit user/group rules instead.
- **Bootstrapping paradox:** during a Headscale outage, existing P2P tunnels stay up, but restarted nodes cannot fetch `netmap` or keys. Never route `hs.example.com` through internal split-DNS, and keep a fallback `/etc/hosts` entry for `hs.example.com` on critical servers.
- **Sharding:** watch `process_cpu_seconds_total` and `headscale_mapresponse_sent_total`; as churning fleets pass ~250–500 nodes (or approach 1,000), shard independent regions/environments across separate Headscale instances (`hs-eu.example.com`, `hs-us.example.com`) or evaluate custom `Indexed Peer Map` patches (see [CASE_STUDIES.md](CASE_STUDIES.md)).

### 4.4 Multi-Tenancy, Users (Namespaces), and Ownscale

- **One Headscale instance = one tailnet:** by design (see Headscale FAQ), a single Headscale instance manages one tailnet: one shared `100.64.0.0/10` IP space, one MagicDNS `base_domain`, one policy file (`acl.hujson`), and one database.
- **Users (formerly *Namespaces*) ≠ true multi-tenancy:** creating multiple users (`team-a`, `team-b`, `infra`) segments devices logically **inside one tailnet** via `grants` in `acl.hujson`, but all users share the same IP range, MagicDNS suffix, DERP map, and policy file.
- **Options for true multi-tenancy (isolated tailnets):**
  - **Separate Headscale instances:** one Headscale container + SQLite DB + subdomain (`hs-client-a.example.com`, `hs-client-b.example.com`) per tenant behind a shared Caddy/Traefik proxy.
  - **[Ownscale](https://ownscale.net/) (`BSD-3-Clause`, early `v0.1.x`):** open-source self-hosted coordination server and web console built on Headscale for **multiple isolated organizations (tailnets) on one server** (`Caddy` + single `Ownscale` process, SSO/passkeys, one isolated Headscale + SQLite DB per org, HTTP funnels, S3/Azure/FTP replication).
    - *Limitations (`v0.1.16`, Dec 2026):* no embedded DERP; no direct `config.yaml` or Headscale API keys; `linux/amd64` images only; RBAC roles currently match `member`; no automatic import from existing Headscale; one org per account; DNS/auth changes restart that org's Headscale instance.

---

## 5. Future Upgrade Guide: Headscale `0.30.x` & E2E Rehearsal

`v0.30.0-beta.1` is a pre-release; upgrade production to `0.30.x` only after the stable release ships and Web UI (Headplane) + script compatibility is confirmed.

**Before upgrading:**
1. Upgrade to the latest `0.29.x` — direct upgrade to `0.30` is supported only from `0.29.x`.
2. Back up the database: the migration is irreversible (key tables merge into `credentials` and are dropped; rollback requires restoring the `0.29.9` DB and image).
3. Upgrade all Tailscale clients to at least `v1.86.0`.
4. Ensure all nodes hold addresses inside `100.64.0.0/10` and `fd7a:115c:a1e0::/48` (run `headscale nodes backfillips` on `0.29` if you ever changed `prefixes` — removed in `0.30`).
5. Pre-validate your config with the `0.30` binary without stopping the server: `headscale check all /etc/headscale/config.yaml` (`0.30` enforces strict typed config).
6. Rehearse the upgrade in a disposable Docker Compose sandbox: start `0.29.9` with two test Tailscale containers, snapshot `users`/`nodes`/`machine_key`/`node_key`/IPs, switch to the target `0.30.x` image, and verify nodes stay `online`, keys/IPs match, and `tailscale ping` + `ping` succeed (ready-to-run harness: [examples/e2e-upgrade-test](examples/e2e-upgrade-test/)).

**Key breaking changes:**
- **Complete CLI rewrite with no deprecation period:** `--identifier`, `--name`, `--prefix`, `--auth-id`, `-f` are removed; `--expiration` becomes `--expiry`. The CLI refuses to talk to a server of a different major/minor version, and `-o json` fields are renamed.

| `0.29.x` | `0.30.x` |
|---|---|
| `headscale configtest` | `headscale check all` |
| `headscale policy check -f acl.hujson` | `headscale check policy acl.hujson` |
| `headscale health` *(incl. Docker healthcheck)* | `headscale debug health` |
| `headscale preauthkeys create -u 1` | `headscale auth keys create <user>` |
| `headscale apikeys create` | `headscale api keys create` |
| `headscale nodes list-routes` | `headscale nodes routes list` |
| `headscale nodes approve-routes -i 4 -r ...` | `headscale nodes routes set 4 ...` |

- **API & gRPC:** gRPC is removed; `/api/v1` is deprecated (removed in `0.33`); compatible Tailscale API (`/api/v2`) and OAuth clients are added.
- **Policies & routes:** `grants.ip` accepts one port or range per entry (`"tcp:80", "tcp:443"` instead of `"tcp:80,443"`); tags in auth keys must exist in `tagOwners` at registration; `exit-node` requires **both** `0.0.0.0/0` and `::/0` approved.
- **Keys:** use every needed existing key at least once on `0.30`/`0.31` (rehashes bcrypt to SHA-256), and reissue legacy keys (`prefix.secret`, `hskey-auth-legacy-*`) before `0.32`.

**What is new in `0.30.x`:** built-in ACME DNS-01 for `tailscale cert` / `tailscale serve`, `node.device_approval`, remote client updates (`headscale nodes update-client`), `/ready` readiness probe (`503` during start/stop), and TLS certificate reload on `SIGHUP`.
