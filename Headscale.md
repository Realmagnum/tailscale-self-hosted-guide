# Self-Hosted Tailscale on Headscale: Deployment & Operations

🌐 **English** · [Русская версия](ru/Headscale.md)

**Stack:** `Headscale 0.29.9` · `Tailscale (stable)` · `Caddy` or `Traefik` · optional `Headplane 0.8.3` and `AdGuard Home`.

Goal: connect servers across data centers, office subnets, and employee workstations into a single private network (tailnet) so internal services open over HTTPS on your own subdomain (`https://wiki.intra.example.com`) without exposing them to the internet or depending on Tailscale Inc.'s cloud.

> All domains, IP addresses, and subnets in examples are placeholders: replace `example.com`, `203.0.113.10`, and `10.42.0.0/24` with your own values.

### Version Matrix

| Component | Target Branch | Verified On | Notes |
|---|---|---|---|
| **Headscale** | `0.29.x` | `0.29.9` | Current as of Dec 2026; upgrading to `0.30.x` requires CLI and config changes (see Section 9) |
| **Tailscale (clients)** | `stable` | `1.106.x` | Minimum `1.104.4` (`TS-2026-014..017` fixes); Headscale `0.29.6+` rejects `< v1.80.0`; `0.30.x` requires `≥ v1.86.0` |
| **Headplane** *(opt.)* | `0.8.x` | `0.8.3` | Full `0.29.x` compatibility, built-in protection against compromised eMudhra CAs (`0.8.2+`) |
| **AdGuard Home** *(opt.)* | `v0.107.x` | `v0.107.79` | Used as split-DNS for `intra.example.com` |

### Quick Navigation by Scenario

| Scenario / Topic | Where |
|---|---|
| Compact **All-in-One** on one VPS | [Section 2](#2-infrastructure-preparation) & [Section 5](#option-b-split-dns-via-adguard-home-scalable) |
| **OIDC** & **Windows / macOS / Mobile** onboarding | [Section 4](#4-access-node-enrollment--grants-policy) |
| **Edge VPS** public ingress behind CGNAT/NAT | [Section 5](#publishing-selected-services-to-the-internet-edge-vps-pattern) & [examples/edge-vps](examples/edge-vps/Caddyfile) |
| **Proxmox LXC / Docker** subnet router & MTU/GRO | [Section 6](#6-branch-subnets-subnet-router--egress-exit-node) |
| **Headplane 0.8.3** web UI | [Section 7](#7-web-management-ui-headplane--optional) & [examples/hub-traefik-headplane](examples/hub-traefik-headplane/) |
| **Backups (`age`), Litestream S3, & DR restore** | [Section 9](#backups--disaster-recovery-dr) & [examples/backups](examples/backups/) |
| **Headscale `0.30.x`** upgrade & E2E rehearsal | [Section 9](#future-upgrade-notes-headscale-030x-from-v0300-beta1) & [examples/e2e-upgrade-test](examples/e2e-upgrade-test/) |
| **4-layer isolation & Troubleshooting** | [Section 10](#10-acceptance--troubleshooting) |
| **Production case studies & CI/CD, Egress, IoT scenarios** | [CASE_STUDIES.md](CASE_STUDIES.md) |
| **Track 3: GitOps, IaC, K8s, `tsnet`, Prometheus, HA & 1,000+ scale** | [ADVANCED.md](ADVANCED.md) |
| **Open-source alternatives (`NetBird`, `Nebula`, `Yggdrasil`, etc.)** | [ALTERNATIVES.md](ALTERNATIVES.md) |
| **Glossary of Tailscale, Headscale & mesh terms** | [GLOSSARY.md](GLOSSARY.md) |

---

## 1. Architecture: How Components Connect

```text
                    ┌─────────────────── Internet ───────────────────┐
                    │  TCP/443 (HTTPS+WSS)   UDP/3478 (STUN)  TCP/80 │
                    │                        ▼                       │
                    │         ┌─────────────────────────────┐        │
                    │         │   Hub VPS (203.0.113.10)    │        │
                    │         │  outside tailnet OR all-in-1│        │
                    │         │   (with --accept-dns=false) │        │
                    │         │  Caddy / Traefik (TLS)      │        │
                    │         │   ├─ headscale :8080        │        │
                    │         │   │   └─ embedded DERP /derp│        │
                    │         │   └─ headplane :3000 /admin │        │
                    │         └──────────────┬──────────────┘        │
                    └────────────────────────┼───────────────────────┘
                                             │ Control Protocol (HTTPS/WSS, POST + Upgrade)
       ┌──────────────────┬──────────────────┼──────────────────┬──────────────────┐
       ▼                  ▼                  ▼                  ▼                  ▼
  Server wiki-01     Laptop/PC          Node dns-01       subnet-router       exit-node
  100.64.0.2         100.64.0.3         100.64.0.1        LAN 10.42.0.0/24    (egress node)
       │                  │                  ▲
       │   Data plane:    │                  │ Split DNS (intra.example.com)
       └────── WireGuard P2P (UDP 41641) ────┘
               or fallback DERP (TCP 443 via hub)

Client DNS resolution:
  query ──► 100.100.100.100 (MagicDNS)
              ├─ *.ts.example.com    ──► Headscale (tailnet node IPs)
              ├─ *.intra.example.com ──► extra_records OR AdGuard (100.64.0.1:53)
              └─ rest of internet    ──► local ISP/office DNS
```

### Component Roles

| Component | Purpose | Where It Runs |
|---|---|---|
| **Headscale** | Control plane: registers nodes, assigns IPs from `100.64.0.0/10`, distributes public keys, network map (netmap), routes, DNS, and access policy. | Hub VPS, `:8080` internal |
| **Reverse proxy** (`Caddy` / `Traefik`) | Terminates TLS on `:443`, proxies WebSocket with `POST` and `Upgrade: tailscale-control-protocol` to Headscale. | Hub VPS, `:80`/`:443` |
| **Embedded DERP + STUN** | STUN (`3478/udp`) helps nodes discover public addresses behind NAT. When direct UDP fails, DERP (`443/tcp` via `/derp`) relays encrypted traffic. | Hub VPS, inside Headscale |
| **Tailscale client** | Establishes WireGuard tunnels between peers, intercepts DNS on `100.100.100.100`. | Every node |
| **AdGuard Home** *(optional)* | Split-DNS for `intra.example.com` when you have many records or frequent changes. | Dedicated `dns-01` node **or** hub in all-in-one |
| **Subnet router** | Linux gateway in an office/DC exposing LAN (`10.42.0.0/24`) to devices without Tailscale. | Node inside target LAN |
| **Exit node** | Internet egress gateway for nodes on untrusted networks. | Dedicated VPS/node |
| **Headplane** *(optional)* | Web UI over Headscale API (nodes, keys, routes). | Hub VPS, `:3000` (`/admin`) |

### The Three-Domain Rule

Separate zones from day one so an internal DNS outage never breaks the control plane:

1. `hs.example.com` — **public hub FQDN**. Single public `A` record (`203.0.113.10`, `AAAA` only with working IPv6). Strictly **DNS-only** (no Cloudflare Proxy or CDN): proxying breaks `POST` WebSocket upgrades in the control protocol and DERP.
2. `ts.example.com` — **internal node domain** (`dns.base_domain`, MagicDNS). Never publish it in external DNS and never create a public wildcard `*.ts.example.com`. Otherwise, if MagicDNS fails, clients will hit the public IP instead of `100.64.x.x`.
3. `intra.example.com` — **internal services domain** (`wiki.intra.example.com`). Separated from `example.com` so an internal DNS failure never breaks `hs.example.com` or your public website.

### Three Rollout Stages

1. **Pilot:** one hub VPS, one application server, one laptop. Verify connectivity and access rules.
2. **Services & Branches:** publish services on `intra.example.com`, connect office subnets via subnet routers, optionally add Headplane and exit nodes.
3. **Operations:** automated backups, data-plane monitoring, eliminating single points of failure (SPOFs).

### Multi-Tenancy, Users (Namespaces), and Ownscale

- **One Headscale instance = one tailnet:** By design (see Headscale FAQ), a single Headscale instance manages one tailnet: one shared `100.64.0.0/10` IP space, one MagicDNS `base_domain`, one policy file (`acl.hujson`), and one database.
- **Users (formerly *Namespaces*, "multi-user" mode) ≠ true multi-tenancy:** Earlier Headscale releases called this entity **Namespaces**; in `0.29.x` it is named **Users** (`headscale users create`). Creating multiple users (`team-a`, `team-b`, `infra`) separates devices logically **inside one tailnet** and lets you isolate traffic between them via `grants` in `acl.hujson`. It is **not full multi-tenancy**: all users still share the same IP range, MagicDNS suffix, DNS settings, DERP map, and a single policy file, with no per-tenant admin console or separate database.
- **Options when true multi-tenancy is required (isolated tailnets for independent teams or clients):**
  - **Separate Headscale instances:** run one Headscale container + SQLite DB + subdomain (`hs-client-a.example.com`, `hs-client-b.example.com`) per tenant behind a shared Caddy/Traefik reverse proxy. Gives full control over `config.yaml`, embedded DERP, and Headscale API/Headplane.
  - **[Ownscale](https://ownscale.net/) (`BSD-3-Clause`, early `v0.1.x`):** an open-source self-hosted coordination server and web console built on top of Headscale specifically to host **multiple isolated organizations (tailnets) on one server**.
    - *How it works:* runs as two containers (`Caddy` + single `Ownscale` process), serving a web console (`console.<BASE_DOMAIN>`) with SSO/passkeys, **one isolated Headscale instance and SQLite DB per organization** (`<org>.<BASE_DOMAIN>`), built-in HTTP funnels (`<subdomain>-<org>.<CONTENT_DOMAIN>`), and continuous SQLite replication to S3/Azure/FTP.
    - *Current limitations (`v0.1.16`, Dec 2026):* no embedded DERP server (uses Tailscale DERPs, `ownscale.net`, or your own standalone `derper`); no direct `config.yaml` or Headscale API keys (managed via console / `osa headscale`, no `override_local_dns` toggle, fixed IP ranges and 180-day key expiry); `linux/amd64` images only; RBAC roles (`network_admin`, `it_admin`, `auditor`) currently match `member`; no automatic import from an existing Headscale instance (nodes re-enroll, policy is pasted manually); one organization per account; changing DNS/auth settings restarts that organization's Headscale instance.

---

## 2. Infrastructure Preparation

1. **Hub (VPS):** modern Linux with a static public IPv4 and Docker Compose v2. Choose one topology:
   - **Option 1 — Split (officially recommended per Headscale FAQ):** keep the hub VPS outside the tailnet (`Headscale` + proxy + `Headplane`); run `AdGuard Home` (`dns-01`) and web services on nodes inside the tailnet.
   - **Option 2 — Compact all-in-one on a single VPS (field-tested):** install the `tailscale` client on the same VPS (`100.64.0.1`) alongside `AdGuard Home` (`network_mode: host`, listening on `100.64.0.1:53`). One server covers hub, DERP, split-DNS, internal reverse proxy, and local data-plane canary checks (`tailscale ping --tsmp`).
   - **Four mandatory rules for all-in-one** (without them, FAQ conflicts will trigger):
     1. Always run the hub's Tailscale client with `--accept-dns=false` (prevents a DNS loop on the hub).
     2. **Never** advertise `--advertise-routes` (`subnet-router`) or `--advertise-exit-node` from the hub — use dedicated nodes.
     3. Bind port `53/tcp+udp` **strictly** to `100.64.0.1` and `127.0.0.1` — port `53` on the public IP must stay closed on IPv4 and IPv6. On Ubuntu with `systemd-resolved`, `127.0.0.53:53` is occupied, so bind AdGuard to `100.64.0.1:53`, not `0.0.0.0:53`.
     4. Co-locating is not officially supported by Headscale FAQ: if routing behaves unexpectedly on the hub, inspect `ip route show table 52`.
2. **Hub Firewall:**
   - Allow from internet: `443/tcp` (HTTPS + DERP), `3478/udp` (STUN), `80/tcp` (only if using ACME HTTP-01).
   - Block from internet: `53/tcp+udp`, `8080`, `9090` (metrics), `50443` (gRPC), `3000` (Headplane).
   - **Docker vs. UFW warning:** Docker publishes ports via `iptables`, bypassing `ufw` rules. Either omit `ports:` for internal services (keeping them on the Docker network) or bind strictly to `127.0.0.1:<port>:<port>`. Verify on both IPv4 and IPv6.
3. **Address Space Check:** Tailscale uses `100.64.0.0/10` (CGNAT) and `fd7a:115c:a1e0::/48`. Confirm this range does not overlap with office LANs or other VPNs. Other ranges are unsupported for tailnet nodes.

---

## 3. Deploying Headscale & Embedded DERP (Pilot)

Create working directories on the hub and restrict permissions:

```bash
mkdir -p /opt/headscale/{config,data,run}
chmod 700 /opt/headscale/data
```

### Configuration `/opt/headscale/config/config.yaml`

Complete self-contained config for **Headscale 0.29.9**. Do not blindly copy `config-example.yaml`: it contains a demo IP `198.51.100.1` under `derp.server` that breaks relaying if left behind.

```yaml
server_url: https://hs.example.com
listen_addr: 0.0.0.0:8080
metrics_listen_addr: 0.0.0.0:9090
grpc_listen_addr: 127.0.0.1:50443
grpc_allow_insecure: false

# Bridge containers see host Caddy from the Docker bridge gateway IP, not 127.0.0.1.
# 127.0.0.1/32 only applies to network_mode: host or bare-metal Headscale.
trusted_proxies:
  - 127.0.0.1/32
  - 172.28.0.0/24
  - 172.18.0.0/16

noise:
  private_key_path: /var/lib/headscale/noise_private.key

prefixes:
  v4: 100.64.0.0/10
  v6: fd7a:115c:a1e0::/48
  allocation: sequential

database:
  type: sqlite
  sqlite:
    path: /var/lib/headscale/db.sqlite
    write_ahead_log: true
    wal_autocheckpoint: 1000

policy:
  mode: file
  path: /etc/headscale/acl.hujson

derp:
  server:
    enabled: true
    region_id: 999
    region_code: corp
    region_name: "Corporate DERP"
    verify_clients: true
    private_key_path: /var/lib/headscale/derp_server_private.key
    stun_listen_addr: "0.0.0.0:3478"
    automatically_add_embedded_derp_region: true
    ipv4: 203.0.113.10
    # ipv6: 2001:db8::10   # add only if IPv6 is working
  # [] = own DERP only (autonomy, but SPOF).
  # For fallback, add https://controlplane.tailscale.com/derpmap/default
  urls: []
  paths: []
  auto_update_enabled: false

dns:
  magic_dns: true
  base_domain: ts.example.com
  # false preserves local office DNS and captive portals;
  # true in 0.29.9 requires a non-empty nameservers.global list
  override_local_dns: false
  nameservers:
    global: []
    split: {}
  extra_records: []

unix_socket: /var/run/headscale/headscale.sock
unix_socket_permission: "0770"

log:
  level: info
  format: text

logtail:
  enabled: false
taildrop:
  enabled: true
auto_update:
  enabled: false
disable_check_updates: true
```

### Reverse Proxy Options & `compose.yaml`

#### Option 1: Host Caddy (simpler for a clean VPS)

Install Caddy and write `/etc/caddy/Caddyfile`:

```caddyfile
http://hs.example.com {
    handle /generate_204 {
        respond 204
    }
    handle * {
        redir https://{host}{uri}
    }
}

hs.example.com {
    reverse_proxy 127.0.0.1:8080 {
        header_up True-Client-IP {remote_host}
        header_up X-Real-IP {remote_host}
    }
}
```

Reload with `sudo systemctl reload caddy`. Use `/opt/headscale/compose.yaml`:

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports:
      - "3478:3478/udp"
      - "127.0.0.1:8080:8080"
      - "127.0.0.1:9090:9090"
    volumes:
      - ./config:/etc/headscale
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    healthcheck:
      test: ["CMD", "headscale", "health"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s
    networks:
      - headscale-net

networks:
  headscale-net:
    ipam:
      config:
        - subnet: 172.28.0.0/24
```

#### Option 2: Existing Traefik (Docker network `proxy`)

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports:
      - "3478:3478/udp"
    volumes:
      - ./config:/etc/headscale
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    healthcheck:
      test: ["CMD", "headscale", "health"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s
    networks:
      - proxy
    labels:
      - traefik.enable=true
      - traefik.http.routers.headscale.rule=Host(`hs.example.com`)
      - traefik.http.routers.headscale.entrypoints=websecure
      - traefik.http.routers.headscale.tls.certresolver=le
      - traefik.http.routers.headscale.priority=10
      - traefik.http.services.headscale.loadbalancer.server.port=8080

networks:
  proxy:
    external: true
```

> If using Nginx: enable `proxy_http_version 1.1`, `proxy_buffering off`, and forward `Upgrade` / `Connection` headers (for `tailscale-control-protocol`).

### First Start & Verification

Start with default-deny, validate the config via `run --rm` (the container is not running yet, so `exec` would fail), and bring up the service:

```bash
cd /opt/headscale
echo '{"grants":[]}' > config/acl.hujson
docker compose run --rm headscale configtest
docker compose up -d

curl -fsS https://hs.example.com/health
# Expected: {"status":"pass"}

curl -fsS -o /dev/null -w 'derp=%{http_code}\n' https://hs.example.com/derp/probe
# Expected: derp=200 (plain GET /derp returns 426 — this is normal)

ss -lunp | grep 3478
# Expected: listening socket 0.0.0.0:3478

# Helper alias for current shell session on the hub
hs() { docker compose -f /opt/headscale/compose.yaml exec headscale headscale "$@"; }
```

---

## 4. Access, Node Enrollment & Grants Policy

Headscale distinguishes two node types:
- **Personal devices** (laptops, phones) — owned by a user (`anna@`).
- **Servers and gateways** — owned by tags (`tag:srv`, `tag:dns`, `tag:router`) under the system owner `tagged-devices`. Their keys do not expire by timer.

Create users:

```bash
hs users create infra
hs users create anna
```

### Configuring Grants Policy (`/opt/headscale/config/acl.hujson`)

Configure the policy before enrolling nodes so `tagOwners` already exists when tagged servers join. Use `grants` instead of legacy `acls`. **Important:** tagged nodes (`tag:srv`) do not inherit user permissions — inbound access to them must be explicitly granted, otherwise `tailscale ping` succeeds while new inbound TCP connections are blocked.

```jsonc
{
  "tagOwners": {
    "tag:srv": ["infra@"],
    "tag:dns": ["infra@"],
    "tag:router": ["infra@"],
    "tag:exit": ["infra@"]
  },
  "groups": {
    "group:admins": ["infra@"],
    "group:users": ["anna@"]
  },
  "grants": [
    // Admins — full access to servers and gateways
    {
      "src": ["group:admins"],
      "dst": ["tag:srv", "tag:dns", "tag:router", "tag:exit"],
      "ip": ["*"]
    },
    // Employees — HTTPS to app servers and DNS to dns-01 only
    {
      "src": ["group:users"],
      "dst": ["tag:srv"],
      "ip": ["tcp:443"]
    },
    {
      "src": ["group:users"],
      "dst": ["tag:dns"],
      "ip": ["udp:53", "tcp:53"]
    }
  ]
}
```

Validate and reload without restarting the server:

```bash
hs policy check -f /etc/headscale/acl.hujson
# On a stopped server add: --bypass-grpc-and-access-database-directly
docker compose -f /opt/headscale/compose.yaml kill -s HUP headscale
```

> **OIDC groups caveat:** Headscale supports user authentication via OIDC (Keycloak, Authentik, Entra ID, Google), **but OIDC groups for ACLs/grants are not implemented yet** (planned for the `v0.33` milestone). Keep `groups` defined in `acl.hujson`.

Minimal `oidc:` block for `/opt/headscale/config/config.yaml` (`0.29.9`):

```yaml
oidc:
  only_start_if_oidc_is_available: false   # keep false so temporary IdP outages do not block Headscale startup
  issuer: "https://auth.example.com/application/o/headscale/"
  client_id: "headscale"
  client_secret_path: /etc/headscale/oidc_secret
  expiry: 180d
  use_expiry_from_token: false
  allowed_domains: ["example.com"]
  pkce:
    enabled: true
    method: S256
```

### Enrolling Servers & Clients

Install the Tailscale client (strictly **stable** channel, even minor versions). On Linux, enable the service: `sudo systemctl enable --now tailscaled`.

```bash
# Debian / Ubuntu — explicit stable apt repository (recommended for servers)
. /etc/os-release
curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.noarmor.gpg" \
  | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.tailscale-keyring.list" \
  | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
sudo apt-get update && sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y tailscale
sudo systemctl enable --now tailscaled
# Alternative: inspect and run the official installer:
# curl -fsSL https://tailscale.com/install.sh -o install-tailscale.sh && less install-tailscale.sh && sudo sh install-tailscale.sh
```

**Windows, macOS, iOS & Android:**
- **Windows:** run `tailscale login --login-server=https://hs.example.com`. For fleet/GPO rollout, set `REG_SZ` `LoginURL` = `https://hs.example.com` under `HKLM\SOFTWARE\Tailscale IPN`.
- **macOS:** Option-click the menu bar icon → **Debug → Custom Login Server**, or run `defaults write io.tailscale.ipn.macos ControlURL https://hs.example.com` (Standalone pkg uses `io.tailscale.ipn.macsys` or an MDM profile).
- **iOS / Android:** open the sign-in menu → **Use alternate server** → `https://hs.example.com` (requires a publicly trusted TLS certificate on `hs.example.com`; self-signed certs fail on mobile).

**Method A: Pre-auth key (for servers and automation)**

```bash
# On hub: single-use key for a tagged server (--user not needed; tag comes from the key)
hs preauthkeys create --tags tag:srv --expiration 1h
# For CI runners or short-lived containers that should auto-remove on stop, add --ephemeral:
hs preauthkeys create --ephemeral --tags tag:srv --expiration 1h

# On server wiki-01 (--advertise-tags is not needed with a tagged authkey; it is required for interactive login)
sudo tailscale up --login-server=https://hs.example.com --hostname=wiki-01 --authkey=<PREAUTH_KEY>
```

For a personal device, look up the numeric `USER_ID` first, then create the key:

```bash
hs users list
hs preauthkeys create --user <USER_ID> --expiration 1h
```

**Method B: Interactive registration (for employees)**

```bash
# On laptop (Windows/macOS — without sudo, via CLI or GUI custom server settings)
sudo tailscale up --login-server=https://hs.example.com --hostname=anna-pc
```

The client prints a URL containing `auth-id`. Verify it with the employee and approve on the hub:

```bash
hs auth register --auth-id <AUTH_ID> --user anna
```

Check registered nodes and assigned IPs:

```bash
hs nodes list
# On server wiki-01 (e.g., 100.64.0.2):
tailscale ip -4
```

**Migrating from Tailscale SaaS:** there is no automatic database migration — nodes re-enroll from scratch and policies are ported manually to `grants`. An already-authenticated client silently ignores `--login-server` until you log it out first:

```bash
sudo tailscale logout
sudo tailscale up --login-server=https://hs.example.com --reset
```

### Pilot Verification from Laptop

```bash
tailscale status
tailscale ping wiki-01.ts.example.com
tailscale debug derp corp
tailscale netcheck
```

`netcheck` should show your `corp` region with real latency. `tailscale ping` verifies tunnel reachability; application port `443` is tested in the next step.

---

## 5. Internal DNS & Publishing Services on Your Subdomain

On `wiki-01` (`100.64.0.2`), run an HTTPS reverse proxy (Caddy, Nginx, or Traefik) listening on `100.64.0.2:443` for `wiki.intra.example.com` and proxying to the local app (`http://127.0.0.1:3000`). Issue TLS certificates via **ACME DNS-01** (no need to expose ports 80/443 to the internet) or an internal CA trusted by company devices.

Choose one of two name-resolution methods for `wiki.intra.example.com`:

### Option A: Built-in Headscale Records (Simple Start)

Best when services are few and rarely change (`A` and `AAAA` only).

In `/opt/headscale/config/config.yaml`:

```yaml
dns:
  magic_dns: true
  base_domain: ts.example.com
  override_local_dns: false
  extra_records:
    - name: "wiki.intra.example.com"
      type: "A"
      value: "100.64.0.2"
```

Or move records to `extra_records_path: /var/lib/headscale/extra-records.json` — Headscale watches it by checksum and applies changes without a restart.

Apply config: `hs configtest && docker compose restart headscale`.

### Option B: Split-DNS via AdGuard Home (Scalable)

Best when you have many services, need CNAMEs/wildcards, or already run corporate DNS. If switching from Option A, clear `extra_records: []`.

1. Enroll a dedicated `dns-01` node with `tag:dns` (e.g., `100.64.0.1`) and **disable tailnet DNS acceptance on it** to prevent a loop:
   ```bash
   sudo tailscale set --accept-dns=false
   ```
2. Install AdGuard Home. In `AdGuardHome.yaml`, bind `dns.bind_hosts` strictly to `[100.64.0.1, 127.0.0.1]` (port `53`) and keep `http.address` on `127.0.0.1:3000`. Set external upstreams (e.g., `1.1.1.1`, `9.9.9.9`).
3. Under **Filters → DNS rewrites**, add `wiki.intra.example.com → 100.64.0.2`.
4. On the hub in `/opt/headscale/config/config.yaml`, add the split zone:
   ```yaml
   dns:
     magic_dns: true
     base_domain: ts.example.com
     override_local_dns: false
     nameservers:
       global: []
       split:
         intra.example.com:
           - 100.64.0.1
   ```
5. Restart Headscale and verify from the laptop:
   ```bash
   dig +short @100.64.0.1 wiki.intra.example.com
   ```

**For the all-in-one scenario (AdGuard Home on the hub itself):**
1. Join the hub to the tailnet with `tag:dns` and DNS acceptance disabled:
   ```bash
   sudo tailscale up --login-server=https://hs.example.com --hostname=hub-dns --accept-dns=false --authkey=<PREAUTH_KEY>
   ```
2. Run AdGuard Home in `host` networking (`/opt/adguardhome/compose.yaml`):
   ```yaml
   services:
     adguardhome:
       image: adguard/adguardhome:v0.107.79
       container_name: adguardhome
       restart: unless-stopped
       network_mode: host
       volumes:
         - ./work:/opt/adguardhome/work
         - ./conf:/opt/adguardhome/conf
   ```
3. Set `dns.bind_hosts: [100.64.0.1, 127.0.0.1]` and `http.address: 127.0.0.1:3000` (or `100.64.0.1:3001`, never `0.0.0.0`). After a VPS reboot, the container may start before `tailscale0` is up — verify with `ss -lunp | grep 100.64.0.1:53` (or add `After=tailscaled.service` to Docker).

> **Main DNS Pitfalls:**
> - On Linux clients using corporate DNS, enable `sudo tailscale set --accept-dns=true`.
> - Never point split-DNS at the apex domain `example.com` if `hs.example.com` lives under it: if `dns-01` goes down, clients cannot reconnect to the hub.

### Publishing Selected Services to the Internet (Edge VPS Pattern)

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
       "tag:srv": ["infra@"]
     },
     "grants": [
       // Edge VPS reaches ONLY published app ports — never SSH (22) or LAN subnets
       {
         "src": ["tag:edge"],
         "dst": ["tag:srv"],
         "ip": ["tcp:5678", "tcp:8080"]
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
           path /admin/* /webhook/*
           not remote_ip 100.64.0.0/10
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

---

## 6. Branch Subnets (Subnet Router) & Egress (Exit Node)

### Connecting an Office LAN (Subnet Router)

For printers, NAS devices, or legacy servers that cannot run Tailscale, deploy one Linux gateway (`branch-gw`, `tag:router`) inside that LAN (`10.42.0.0/24`). Branch CIDRs must not overlap.

1. **On `branch-gw`**, enable IP forwarding and advertise the route:
   ```bash
   cat <<'EOF' | sudo tee /etc/sysctl.d/99-tailscale-forward.conf
   net.ipv4.ip_forward = 1
   net.ipv6.conf.all.forwarding = 1
   EOF
   sudo sysctl --system

   sudo tailscale set --advertise-routes=10.42.0.0/24
   ```
2. **On the hub**, find the gateway ID and approve the route:
   ```bash
   hs nodes list-routes
   hs nodes approve-routes --identifier <ID> --routes 10.42.0.0/24
   ```
   *(To auto-approve, add `"autoApprovers": {"routes": {"10.42.0.0/24": ["tag:router"]}}` to `acl.hujson`.)*
3. **On Linux clients**, enable route acceptance: `sudo tailscale set --accept-routes=true` (Windows, macOS, iOS, and Android accept them by default).
4. **In `acl.hujson`**, allow required ports to the target LAN IP (e.g., `"dst": ["10.42.0.20"]`, `"ip": ["tcp:443"]`).

By default, the gateway performs SNAT: LAN devices see traffic coming from the gateway's LAN IP. For bidirectional site-to-site routing without SNAT, configure reciprocal routes and disable SNAT (`--snat-subnet-routes=false`).

**Linux `subnet-router` performance & pitfalls:**
- **UDP GRO forwarding (Linux kernel ≥ 6.2):** on high-throughput gateways, enable UDP coalescing on the physical NIC (never on `tailscale0`) with `rx-gro-list off` to prevent silent packet drops across the TUN boundary:
  ```bash
  NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
  sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
  ```
  `ethtool` settings reset on reboot and `networkd-dispatcher` is often missing on minimal OS/LXCs — persist via a `systemd` unit `/etc/systemd/system/tailscale-ethtool.service` (`Type=oneshot`, `After=network-online.target`; template: [examples/systemd/tailscale-ethtool.service](examples/systemd/tailscale-ethtool.service)).
- **MTU / PMTUD in site-to-site:** `tailscale0` uses MTU `1280` vs. LAN `1500`. If an intermediate firewall drops ICMP `Fragmentation Needed`, small packets work while HTTPS/SSH stall. Enable TCP MSS clamping and persist it (`iptables-persistent` / `netfilter-persistent save`, or `nftables` `tcp flags syn tcp option maxseg size set rt mtu`):
  ```bash
  sudo iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ```
- **Asymmetric routing without SNAT (`--snat-subnet-routes=false`):** add static routes on the office's primary router for `100.64.0.0/10` and remote LANs pointing to the subnet router's LAN IP. On multi-homed Linux gateways, set loose RPF (`net.ipv4.conf.all.rp_filter = 2`) so return packets are not dropped.
- **Dedicated clean LXC/VM (avoid Docker hosts and hypervisors):** Docker sets the `FORWARD` chain policy to `DROP` (blocking `tailscale0 ↔ LAN` transit unless explicitly opened in `DOCKER-USER`) and mixes legacy `iptables` with distro `nftables`. If netfilter backends conflict, set `TS_DEBUG_FIREWALL_MODE=auto|iptables|nftables` in `/etc/default/tailscaled`. Isolating the gateway in its own minimal LXC/VM avoids firewall conflicts, prevents app/Docker restarts from severing LAN access, and simplifies hypervisor migration.
- **Host firewalls (`ufw` / `firewalld`):** even with `net.ipv4.ip_forward=1`, `ufw` blocks transit when `DEFAULT_FORWARD_POLICY="DROP"` in `/etc/default/ufw`, and `firewalld` needs `firewall-cmd --permanent --add-masquerade`.
- **Unprivileged Proxmox LXC (Tailscale KB1130):** pass through `/dev/net/tun` in `/etc/pve/lxc/<CTID>.conf` (`lxc.cgroup2.devices.allow: c 10:200 rwm` and `lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file`, or `pct set <CTID> --dev0 /dev/net/tun --features nesting=1`). Never use `--tun=userspace-networking` for a subnet router — it cannot manage kernel routing cleanly and cuts throughput.
- **Never enable `--accept-routes=true` inside the advertised LAN:** Linux defaults to `--accept-routes=false` to avoid loops. Enabling it on the `subnet-router` itself or on Linux hosts physically inside `10.42.0.0/24` causes policy table `table 52` (`ip route show table 52`) to hijack local LAN traffic.
- **`ts-forward` / `ts-input` trap on tailnet-enrolled LAN hosts:** if a Linux/Docker host in the LAN also runs its own Tailscale client, reaching its LAN IP through the subnet router fails because return packets to `100.64.0.0/10` enter `tailscale0` and are dropped by `ts-forward` (and `ts-input` drops `100.64.0.0/10` sources arriving on non-`tailscale0` interfaces when `netfilter-mode=on`). Connect to tailnet-enrolled hosts via their Tailscale IP (`100.64.x.x`) directly; use the subnet router for devices without Tailscale.
- **Persist `ip_forward=1` & `--stateful-filtering`:** if `net.ipv4.ip_forward=0` on the LXC/router, LAN traffic and split-DNS targeting a LAN resolver fail silently even when the route is approved (rebooting the LXC does not fix it — persist in `/etc/sysctl.d/99-tailscale-forward.conf`). Keep `--stateful-filtering=false` (default) unless intentionally dropping unsolicited inbound tailnet flows.

For high availability, deploy a second gateway in the same branch advertising `10.42.0.0/24` (with `--accept-routes=false` on both gateways). Headscale 0.29.9's built-in HA probing (`node.routes.ha`, 10s interval, 5s timeout) fails over automatically.

### Internet Egress (Exit Node)

1. On a dedicated server (`tag:exit`), enable `ip_forward=1` (as above) and advertise exit capability:
   ```bash
   sudo tailscale set --advertise-exit-node
   ```
2. On the hub, approve the default route (`::/0` is approved automatically):
   ```bash
   hs nodes list-routes
   hs nodes approve-routes --identifier <ID> --routes 0.0.0.0/0
   ```
3. In `acl.hujson`, explicitly allow `autogroup:internet`:
   ```jsonc
   {"src": ["group:users"], "dst": ["autogroup:internet"], "ip": ["*"]}
   ```
4. On the client: `sudo tailscale set --exit-node=<exit-ip> --exit-node-allow-lan-access`.

> **IPv6 / NAT64 note:** only publish an `AAAA` record for `hs.example.com` when both `:443/tcp` and STUN `:3478/udp` (`derp.server.ipv6`) are reachable over IPv6; otherwise IPv6-only mobile networks fail STUN and fall back to DERP. If routing IPv6 via an exit node, configure IPv6 masquerading (`ip6tables`/`nftables`) alongside IPv4.

---

## 7. Web Management UI (Headplane — Optional)

Headplane (`0.8.3`) provides a web console for nodes, keys, and routes.

1. Create a Headscale API key (shown once):
   ```bash
   hs apikeys create --expiration 90d
   ```
2. Create `/opt/headscale/headplane/config.yaml` (generate a 32-character `cookie_secret` with `openssl rand -hex 16`, and mount a persistent volume `- ./headplane/data:/var/lib/headplane` in `compose.yaml`):
   ```yaml
   server:
     host: "0.0.0.0"
     port: 3000
     base_path: "/admin"
     base_url: "https://hs.example.com"
     cookie_secret: "<32-char-random-secret>"
     cookie_secure: true
     data_path: "/var/lib/headplane"

   headscale:
     url: "http://headscale:8080"
     public_url: "https://hs.example.com"
     config_path: "/etc/headscale/config.yaml"

   integration:
     docker:
       enabled: false
   ```
   Add `headplane` to `/opt/headscale/compose.yaml` (full Traefik + Headplane example: [examples/hub-traefik-headplane](examples/hub-traefik-headplane/)):
   ```yaml
     headplane:
       image: ghcr.io/tale/headplane:0.8.3
       container_name: headplane
       restart: unless-stopped
       ports:
         - "127.0.0.1:3000:3000"   # omit ports: when using Traefik on the shared proxy network
       volumes:
         - ./headplane/config.yaml:/etc/headplane/config.yaml:ro
         - ./headplane/data:/var/lib/headplane
         - ./config/config.yaml:/etc/headscale/config.yaml:ro
       healthcheck:
         test: ["CMD", "wget", "-qO-", "http://127.0.0.1:3000/admin/healthz"]
         interval: 30s
         timeout: 5s
         retries: 3
   ```
   For Host Caddy, route `/admin*` inside `hs.example.com { ... }` before the default `reverse_proxy 127.0.0.1:8080`:
   ```caddyfile
   handle /admin* {
       # Restrict to trusted admin IPs or wrap with basic_auth / proxy SSO
       reverse_proxy 127.0.0.1:3000
   }
   ```
3. **Headplane Security:**
   - Keep `integration.docker.enabled: false` and **do not mount `/var/run/docker.sock`** — Docker socket access equals `root` on the host.
   - Ensure port `3000` matches in three places: `server.port`, container healthcheck, and Traefik `loadbalancer.server.port`.
   - Give the `/admin` Traefik router higher priority than Headscale's main router (e.g., `priority=20` vs. `10`).
   - Restrict `/admin` by trusted IP or proxy SSO/BasicAuth.

---

## 8. Security

**Threat model:** compromising Headscale gives control over the netmap and keys. DERP sees connection metadata only and cannot decrypt traffic. A subnet router is an entry point into the office LAN.

### Mandatory Controls

1. **Default-deny from day one:** without a policy file, Headscale allows all traffic. Start with `{"grants":[]}` and open access strictly by `source → destination → port`.
2. **Minimal port exposure:** only `443/tcp`, `3478/udp`, and (for HTTP-01) `80/tcp` face the internet. Keep `8080`, `9090`, `50443`, `3000`, and `53` closed externally on both IPv4 and IPv6.
3. **Avoid built-in Tailscale SSH unless required:** major 2026 CVEs targeted built-in SSH (`TS-2026-009`, fixed in `1.98.9`; `TS-2026-014..017` "Tailworm", fixed in `1.104.4`). Use standard OpenSSH over tailnet with `ed25519` keys and restrict `22/tcp` in `acl.hujson`.
4. **DERP protection:** keep `verify_clients: true` so outsiders cannot abuse your relay.
5. **Key lifecycle:**
   - Use single-use pre-auth keys with short TTLs (`1h`–`24h`); never commit them to Git or images.
   - Issue API keys with bounded lifetimes (`90d`, never indefinite) and revoke on staff changes.
   - Keep `noise_private.key` and `derp_server_private.key` at mode `600`.
6. **Real client IPs in logs:** configure `trusted_proxies` in `config.yaml`, otherwise logs only show your reverse proxy's IP.
7. **Application-level auth:** tailnet membership does not replace authentication inside apps (`wiki`, databases, admin panels).
8. **Offboarding & lost devices:** immediately expire the node (`hs nodes expire --identifier <ID>`), disable IdP/OIDC access, and revoke active app sessions.
9. **Hub & Edge VPS baseline hardening:** before setting `PasswordAuthentication no` and `PermitRootLogin prohibit-password`, verify `authorized_keys` is non-empty and test a second SSH session; enable `fail2ban` with incremental bans (`bantime.increment = true`); cap `systemd-journald` (`/etc/systemd/journald.conf.d/size.conf`: `SystemMaxUse=500M`, `MaxRetentionSec=1month`) so logs do not fill small VPS disks and break SQLite; on VPS hosts inside the tailnet, allow `ufw allow in on tailscale0`.

### Security Gate Checklist

- [ ] `hs.example.com` `A` record is DNS-only (no CDN proxy).
- [ ] Only `443/tcp`, `3478/udp` (and `80/tcp` for HTTP-01) are open externally; `8080/9090/3000/53` are closed on IPv4 and IPv6.
- [ ] `acl.hujson` enforces default-deny and explicit `grants` (no `* → *`).
- [ ] `config.yaml` sets `trusted_proxies`, `verify_clients: true`, `logtail.enabled: false`.
- [ ] `config/` and `data/` backups verified by a test restore.

Run [headscale-audit.sh](skills/headscale-ops/scripts/headscale-audit.sh) on the hub for an automated read-only check of this gate.

---

## 9. Operations, Upgrades, Backups & Resilience

### Versions & Upgrade Strategy

- **Headscale (`0.29.x`):** pin the image tag (`headscale/headscale:0.29.9`), never use `:latest`. Auto-updates are safe only for **patch releases** within the same minor branch (`0.29.8 → 0.29.9`) with a ≥ 24h release-age delay, automatic SQLite backup (`.backup` + `PRAGMA integrity_check`), online-node count verification after 20–30s, and automatic rollback. Perform minor upgrades (`0.29 → 0.30`) **manually**, one minor branch at a time.
- **Headplane (`0.8.x`):** pin the tag (`0.8.3` or minor `0.8`, never `:latest`). Across minor jumps (`0.6 → 0.7 → 0.8`), diff `config.yaml` against `config.example.yaml` (move `integration.docker` to root, add required `server.base_url` and `server.data_path`, remove deprecated `config_strict`). For a private corporate CA, pass `NODE_EXTRA_CA_CERTS` instead of rebuilding the image.
- **Tailscale clients:** stay on **stable**. Version skew between an older Headscale and newer client can break WireGuard handshakes while the control plane looks healthy. On Linux, enable automatic package updates with rollback and `apt-mark hold` on `tailscaled` failure (or `unattended-upgrades` via `/etc/apt/apt.conf.d/51unattended-upgrades-tailscale`):
  ```apt
  Unattended-Upgrade::Origins-Pattern {
      "origin=Tailscale,site=pkgs.tailscale.com";
  };
  ```
  Keep Windows and macOS workstations within one minor version of `stable`.

### Future Upgrade Notes: Headscale 0.30.x (from `v0.30.0-beta.1`)

`v0.30.0-beta.1` is a pre-release; upgrade production to `0.30.x` only after the stable release ships and Web UI (Headplane) + script compatibility is confirmed.

**Before upgrading:**
1. Upgrade to the latest `0.29.x` — direct upgrade to `0.30` is supported only from `0.29.x`.
2. Back up the database: the migration is irreversible (key tables merge into `credentials` and are dropped; rollback requires restoring the `0.29.9` DB and image).
3. Upgrade all Tailscale clients to at least `v1.86.0`.
4. Ensure all nodes hold addresses inside `100.64.0.0/10` and `fd7a:115c:a1e0::/48` (run `headscale nodes backfillips` on `0.29` if you ever changed `prefixes` — the command is removed in `0.30`).
5. Pre-validate your config with the `0.30` binary without stopping the server: `headscale check all /etc/headscale/config.yaml`. `0.30` enforces strict typed config — unknown or removed keys halt startup.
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

### Backups & Disaster Recovery (DR)

Critical files: `/opt/headscale/config/` (`config.yaml`, `acl.hujson`) and `/opt/headscale/data/` (`db.sqlite`, `noise_private.key`, `derp_server_private.key`). Losing `noise_private.key` forces re-registering every node.

For a consistent live SQLite backup, use `.backup` instead of `cp` (direct file reads or `cp` during writes can cause `database is locked` or corrupt snapshots). Install `sqlite3` and `age`, verify `PRAGMA integrity_check` on the snapshot, encrypt the entire bundle, and keep 14 days of local retention (`/usr/local/sbin/headscale-backup.sh`, template: [examples/backups/headscale-backup.sh](examples/backups/headscale-backup.sh)):

```bash
#!/bin/sh
set -eu
DEST="/var/backups/headscale"
AGE_PUBKEY="age1YOUR_PUBLIC_KEY_HERE"
STAMP="$(date +%F-%H%M)"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

mkdir -p "$DEST"
sqlite3 /opt/headscale/data/db.sqlite ".backup '$TMPDIR/db.sqlite'"
sqlite3 "$TMPDIR/db.sqlite" "PRAGMA integrity_check;" | grep -qx ok
tar -czf - \
  -C "$TMPDIR" db.sqlite \
  -C /opt/headscale/config config.yaml acl.hujson \
  -C /opt/headscale/data noise_private.key derp_server_private.key \
  | age -r "$AGE_PUBKEY" > "$DEST/headscale-$STAMP.tar.gz.age"

find "$DEST" -type f -name 'headscale-*.tar.gz.age' -mtime +14 -delete
```

Run nightly via a `systemd` timer or `cron`, ship encrypted archives off-host, and test a restore on a disposable machine.

**Restore procedure (critical WAL rule):**
1. Stop Headscale: `docker compose -f /opt/headscale/compose.yaml down`.
2. Decrypt the archive into a temporary directory (`age -d -i /path/to/key.txt ... | tar -xzf - -C "$TMPDIR"`).
3. **Remove old `db.sqlite-wal` and `db.sqlite-shm`** from `/opt/headscale/data/` before copying the restored `db.sqlite` (leaving stale WAL/SHM files corrupts the database on startup).
4. Enforce permissions (`chmod 700 /opt/headscale/data && chmod 600 /opt/headscale/data/*.key`) and validate (`docker compose run --rm headscale configtest`).
5. Start Headscale (`docker compose up -d`) and verify `curl -fsS https://hs.example.com/health`.

**Continuous SQLite replication (Litestream → S3):** when you need RPO in seconds/minutes instead of nightly snapshots (or run on ephemeral/PaaS platforms), attach **Litestream** to stream SQLite WAL continuously to 1–2 S3-compatible buckets:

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

Litestream replicates only `db.sqlite` — back up `config.yaml`, `acl.hujson`, `noise_private.key`, and `derp_server_private.key` separately (encrypted with `age` or in a secrets manager).

### Monitoring, SPOF Removal & Scaling Limits

1. **Monitor data plane, not just control plane:** `/health` only checks the API. Run a periodic canary over the real tunnel:
   ```bash
   tailscale ping --tsmp -c 1 --timeout 4s <peer-ip>
   ```
   Alert via Telegram/ntfy after 2+ consecutive failures. If you do not run Prometheus (`:9090/metrics`), complement the canary with [headscale-node-probe.py](skills/headscale-ops/scripts/headscale-node-probe.py) on a 5-minute `systemd` timer to check `last_seen` for `tag:srv` nodes via `headscale nodes list --output json` and alert on `ntfy`/webhook *(note: `-o json` field names change in `0.30.x`)*.
2. **Eliminate SPOFs in order:**
   - Second `dns-02` node in another location, both IPs in `dns.nameservers.split`.
   - Second `subnet-router` in critical branches.
   - Standalone `derper` in another region (`derp.paths`) or fallback public DERPs in `derp.urls`.

**Standalone multi-region `derper` map (`/etc/headscale/derp.yaml`):** custom regions must use IDs `900–999`:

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

Run `derper` with `-verify-client-url=https://hs.example.com/verify`. Set `-verify-client-url-fail-open=false` for strict security (deny relaying if Headscale is down) or `true` to keep relaying during temporary control-plane outages.

**Scaling limits & outage behavior:**
- Headscale recalculates `netmap` on CPU on every topology change (SQLite WAL is not the bottleneck). One hub easily handles hundreds of static servers, while `~80+` frequently roaming laptops/phones noticeably increase hub CPU usage.
- During a Headscale outage, existing P2P tunnels stay up, but restarted nodes cannot fetch `netmap` or keys. To avoid the **bootstrapping paradox** (a node cannot resolve `hs.example.com` before VPN is up), never route `hs.example.com` through internal split-DNS and keep a fallback `/etc/hosts` entry for `hs.example.com` on critical servers.

---

## 10. Acceptance & Troubleshooting

### External Network Acceptance Checklist (Mobile Hotspot)

1. `tailscale status` — target nodes are `active` or `idle`.
2. `tailscale ping wiki-01.ts.example.com` — responds (direct or via DERP `corp`).
3. `tailscale netcheck` — `corp` region visible with reasonable latency.
4. `getent ahostsv4 wiki-01.ts.example.com` and `getent ahostsv4 wiki.intra.example.com` — both return `100.64.0.2`.
5. `https://wiki.intra.example.com` opens in browser with valid TLS.
6. Negative test: an unauthorized device and a non-VPN internet client cannot reach the service.

### Fast 4-Layer Isolation: Node Unreachable

Check four layers in order:

1. `tailscale ping <ip>` (disco) — checks WireGuard/DERP reachability.
2. `tailscale ping --icmp <ip>` — checks end-to-end ICMP to the OS and return route in the peer's `netmap`.
3. `ping -4 <ip>` vs. `ping -6 <fd7a:...>` — separates IPv6 breakage from IPv4.
4. `curl -v` / `nc -vz <ip> <port>` — checks the application port and OS firewall.

Quick recovery commands:
- `tailscale debug restun` — forces STUN/NAT re-mapping after gateway changes or flapping ports.
- `tailscale debug force-prefer-derp 999` (reset `0`) — tests mixed-DERP issues without editing server config.
- Restart daemon on peers with stale `netmap`: `systemctl restart tailscaled` (Linux), `launchctl kickstart -k system/com.tailscale.tailscaled` (macOS), `Restart-Service Tailscale` (Windows).
- Collect logs for post-mortem: `tailscale debug daemon-logs` and `tailscale bugreport`.

### Troubleshooting Table

| Symptom | What to Check | Fix |
|---|---|---|
| Registration hangs, `login-server` unreachable | `curl -fsS https://hs.example.com/health`, DNS (no CDN proxy), proxy logs | Disable CDN proxy on `A` record; verify `Upgrade: tailscale-control-protocol` and port `:8080` |
| `tailscale status` shows `online`, but traffic fails | `tailscale ping --tsmp <ip>`, `tailscale netcheck`, client and Headscale versions | Update Headscale/clients to current `stable` (fixes capability-version mismatch) |
| `tailscale ping` works, but `ping`/SSH/RDP/HTTPS fails | Node tags in `acl.hujson`, OS firewall (`New-NetFirewallRule` on Windows) | Grant the port to `tag:srv` in `grants`; on Windows allow inbound on `-InterfaceAlias Tailscale` for needed ports only |
| On Windows `ping <name>` fails while `ping -4 <ip>` works | `ping -6 <fd7a:...>` and `nslookup <name>` | Windows prefers `AAAA` (`fd7a:115c:a1e0::x`); fix ICMPv6/IPv6 path or test with `-4` |
| Flapping connectivity with mixed DERP, network switch, or other VPN | Different home DERPs, gateway change in logs, ZeroTier / TUN proxy | Test `tailscale debug force-prefer-derp 999` (or set `urls: []`), run `tailscale debug restun`, disable conflicting overlay |
| Always `relay`, no direct P2P | `tailscale netcheck` on both ends, `ss -lunp \| grep 3478` on hub | Open `3478/udp` on hub; symmetric NAT on both ends is normal and uses DERP |
| `tailscale netcheck` does not list own DERP | `curl -fsS -o /dev/null -w '%{http_code}\n' https://hs.example.com/derp/probe` | Ensure `200`, check `ipv4:` in `derp.server` and absence of demo IP `198.51.100.1` |
| Works by IP, fails by `*.intra` or `*.ts` name | `tailscale dns status`, `dig @100.64.0.1 <name>`, public DNS wildcard | Remove public `*.ts.example.com` wildcard; set `--accept-dns=true` on Linux; `--accept-dns=false` on `dns-01` |
| Name resolves, site does not open | `curl -v --resolve wiki.intra.example.com:443:100.64.0.2 https://wiki.intra.example.com/` | Timeout → `acl.hujson`/firewall; `Connection refused` → proxy on `wiki-01`; `502` → backend app |
| Branch route not working | `hs nodes list-routes`, `sysctl net.ipv4.ip_forward` on gateway, `--accept-routes=true` on Linux | Enable `ip_forward=1`, approve route on hub, allow target IP in `acl.hujson` |
| `ping` works via subnet router, but HTTPS/SSH stalls | PMTUD (`1280`/`1500`) and `ethtool` on gateway's physical NIC | Enable TCP MSS clamping (`--clamp-mss-to-pmtu`) and `ethtool -K <nic> rx-udp-gro-forwarding on rx-gro-list off` |
| No return traffic in site-to-site without SNAT (`--snat-subnet-routes=false`) | Static route on office router and `sysctl net.ipv4.conf.all.rp_filter` | Add return route via gateway LAN IP and set `rp_filter = 2` on Linux gateway |
| Exit node has no internet | `hs nodes list-routes` (`0.0.0.0/0`), `ip_forward=1` on exit node, `acl.hujson` | Approve `0.0.0.0/0` and add `"dst": ["autogroup:internet"]` in `grants` |
| Headscale fails to start after config edit | `docker compose run --rm headscale configtest` | Set `nameservers.global` if `override_local_dns: true`; enable `derp.server.enabled: true` if `derp.urls` is empty |
| `tailscale up --login-server=...` prints no registration URL or reconnects to Tailscale SaaS | `tailscale status` (still logged into old tailnet) | Run `sudo tailscale logout`, then `sudo tailscale up --login-server=https://hs.example.com --reset` |
| Client rejected due to version (`0.29.6+` requires `≥ v1.80.0`, `0.30.x` requires `≥ v1.86.0`) | `tailscale version` on client and Headscale logs | Upgrade the client to current `stable` (`≥ 1.104.4`) |
| `database is locked` in Headscale logs | `lsof /opt/headscale/data/db.sqlite` for external readers/backup scripts | Stop direct reads on `db.sqlite`; always use `sqlite3 ... ".backup ..."` for backups |
| LAN IP of a Linux/Docker host unreachable via subnet router while neighbor LAN IPs work | Check if that host runs its own Tailscale client (`tailscale status`); inspect `ts-forward`/`ts-input` | Access tailnet-enrolled hosts directly by their Tailscale IP (`100.64.x.x`), not via LAN IP through the subnet router |
| `tailscaled` fails in Proxmox LXC or subnet router drops all forwarded traffic | `/dev/net/tun`, `sysctl net.ipv4.ip_forward`, `iptables -L FORWARD -nv`, `/etc/default/ufw`, `ip route show table 52` | Pass `/dev/net/tun` into LXC, move `subnet-router` off Docker hosts to a clean LXC/VM, persist `ip_forward=1`, align `ufw`/`firewalld`/`TS_DEBUG_FIREWALL_MODE`, keep `--accept-routes=false` inside the advertised LAN |
| Headplane unreachable or shows no nodes | Port `3000` in config/Traefik/healthcheck, API key expiry (`hs apikeys list`) | Sync port `3000`, set `/admin` router priority higher, reissue API key |

---

## 11. References

- Headscale: [Requirements](https://headscale.net/stable/setup/requirements/), [Upgrade](https://headscale.net/stable/setup/upgrade/), [DNS](https://headscale.net/stable/ref/dns/), [DERP](https://headscale.net/stable/ref/derp/), [Policy](https://headscale.net/stable/ref/policy/), [Routes](https://headscale.net/stable/ref/routes/), [FAQ](https://headscale.net/stable/about/faq/).
- Tailscale: [Security Bulletins](https://tailscale.com/security-bulletins), [Grants](https://tailscale.com/docs/features/access-control/grants), [Subnet routers](https://tailscale.com/kb/1019/subnets), [Unprivileged LXC](https://tailscale.com/kb/1130/lxc-unprivileged).
- Headplane: [Configuration](https://headplane.net/configuration/).
- Ownscale: [Documentation](https://ownscale.net/docs/), [Limitations](https://ownscale.net/docs/reference/limitations/).
