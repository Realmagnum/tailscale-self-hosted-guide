# Quickstart: 3-Node Headscale Baseline

🌐 **English** · [Русская версия](ru/QUICKSTART.md)

Goal: deploy a minimal working 3-node tailnet in 30–60 minutes — **Hub VPS** (`hs.example.com`, `203.0.113.10`), **Endpoint** (`admin-pc`), and **Office Subnet Router** (`office-gw`, `tag:router`, LAN `10.42.0.0/24`).

```text
admin-pc (100.64.0.2) ──► WireGuard / DERP ──► office-gw (100.64.0.1, tag:router) ──► LAN 10.42.0.0/24
         ▲                                                  ▲
         └────────────── Control: hs.example.com ───────────┘
                           (VPS 203.0.113.10, outside tailnet)
```

## Prerequisites

- **VPS:** Linux with a static public IPv4 and Docker Compose v2.
- **DNS:** `A` record `hs.example.com → 203.0.113.10` strictly **DNS-only** (no CDN proxy).
- **VPS firewall:** allow `443/tcp`, `3478/udp`, `80/tcp`; block `8080`, `9090`, `50443`, `53`.
- **Subnets:** `100.64.0.0/10` must not overlap with `10.42.0.0/24` or other VPNs.

---

## Step 1. Hub VPS (`hs.example.com`)

Install [Caddy](https://caddyserver.com/docs/install) and write `/etc/caddy/Caddyfile`:

```caddyfile
http://hs.example.com {
    handle /generate_204 { respond 204 }
    handle * { redir https://{host}{uri} }
}
hs.example.com {
    reverse_proxy 127.0.0.1:8080 {
        header_up True-Client-IP {remote_host}
        header_up X-Real-IP {remote_host}
    }
}
```

Run `sudo systemctl reload caddy`. Create `/opt/headscale/{config,data,run}` with `chmod 700 /opt/headscale/{data,run}` and `/opt/headscale/config/config.yaml`:

```yaml
server_url: https://hs.example.com
listen_addr: 0.0.0.0:8080
metrics_listen_addr: 0.0.0.0:9090
# Host Caddy -> 127.0.0.1:8080 arrives inside bridge container from Docker bridge gateway IP
trusted_proxies: ["172.28.0.1/32"]
noise: {private_key_path: /var/lib/headscale/noise_private.key}
prefixes: {v4: 100.64.0.0/10, v6: fd7a:115c:a1e0::/48}
database:
  type: sqlite
  sqlite: {path: /var/lib/headscale/db.sqlite, write_ahead_log: true}
policy: {mode: file, path: /etc/headscale/acl.hujson}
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
  urls: []
  auto_update_enabled: false
dns:
  magic_dns: true
  base_domain: ts.example.com
  override_local_dns: false
  nameservers: {global: [], split: {}}
unix_socket: /var/run/headscale/headscale.sock
logtail: {enabled: false}
```

Create `/opt/headscale/compose.yaml`:

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports: ["3478:3478/udp", "127.0.0.1:8080:8080", "127.0.0.1:9090:9090"]
    volumes:
      - ./config:/etc/headscale:ro
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    security_opt: ["no-new-privileges:true"]
    cap_drop: ["ALL"]
    read_only: true
    tmpfs: ["/tmp"]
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

Start and verify:

```bash
cd /opt/headscale
echo '{"grants":[]}' > config/acl.hujson
docker compose run --rm headscale configtest && docker compose up -d
curl -fsS https://hs.example.com/health
curl -fsS -o /dev/null -w 'derp=%{http_code}\n' https://hs.example.com/derp/probe
hs() { docker compose -f /opt/headscale/compose.yaml exec headscale headscale "$@"; }
```

---

## Step 2. User and Grants Policy

```bash
hs users create admin
```

Write `/opt/headscale/config/acl.hujson`:

```jsonc
{
  "tagOwners": {"tag:router": ["admin@"]},
  "grants": [
    {"src": ["admin@"], "dst": ["10.42.0.0/24"], "ip": ["tcp:22", "tcp:443"]}
  ]
}
```

Validate and reload: `hs policy check -f /etc/headscale/acl.hujson && docker compose -f /opt/headscale/compose.yaml kill -s HUP headscale`.

---

## Step 3. Endpoint (`admin-pc`)

Install the Tailscale client (`stable`) — on Debian/Ubuntu, add the explicit `pkgs.tailscale.com` apt repo (see [Headscale.md](Headscale.md#4-access-node-enrollment--grants-policy)). On `admin-pc`:

```bash
sudo tailscale up --login-server=https://hs.example.com --hostname=admin-pc
```

Approve registration on the hub using `AUTH_ID` from the printed URL: `hs auth register --auth-id <AUTH_ID> --user admin`. Run `tailscale netcheck` — region `corp` should appear.

---

## Step 4. Office Subnet Router (`office-gw`)

On the Linux gateway inside `10.42.0.0/24` (use a dedicated minimal LXC/VM, not a Docker host whose `FORWARD DROP` policy blocks transit; on unprivileged Proxmox LXC pass `/dev/net/tun` per `KB1130`, and keep `--accept-routes=false` on the gateway itself):

```bash
cat <<'EOF' | sudo tee /etc/sysctl.d/99-tailscale-forward.conf
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
EOF
sudo sysctl --system

NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
```

Mint a single-use key on the hub: `hs preauthkeys create --tags tag:router --expiration 1h`. On `office-gw`:

```bash
umask 077 && printf '%s' '<PREAUTH_KEY>' | sudo tee /run/tailscale-authkey >/dev/null
sudo tailscale up --login-server=https://hs.example.com --hostname=office-gw --advertise-routes=10.42.0.0/24 --authkey=file:/run/tailscale-authkey
sudo rm -f /run/tailscale-authkey
```

Approve the route on the hub: `hs nodes list-routes`, then `hs nodes approve-routes --identifier <ID> --routes 10.42.0.0/24`. On Linux `admin-pc`, enable route acceptance: `sudo tailscale set --accept-routes=true`.

---

## Step 5. Acceptance (from a mobile network)

1. `tailscale status` — `admin-pc` and `office-gw` are `active`/`idle`.
2. `tailscale netcheck` — `corp` region is visible.
3. `tailscale ping office-gw.ts.example.com` — responds.
4. Reaching a test server in `10.42.0.0/24` on port `22` or `443` succeeds.
5. Access without VPN or without a matching `acl.hujson` grant fails.

**Next:** for internal services on `intra.example.com`, AdGuard split-DNS, Headplane, `exit-node`, backups, and `0.30.x` migration notes, see the [full guide](Headscale.md).
