# Production Case Studies & Reusable Scenarios

🌐 **English** · [Русская версия](ru/CASE_STUDIES.md)

Tailscale and self-hosted Headscale scale from a 3-node homelab or office pilot to multi-cloud engineering teams and 1,000+ edge devices. This document covers **real-world production case studies** (showing applicability, bottlenecks, and limits) followed by **copy-ready scenario blueprints** for `Headscale 0.29.x`.

---

## 1. Real-World Production Case Studies

### 1.1 Berry AI — 1,000+ Edge Vision AI Nodes on Self-Hosted Headscale
- **Source:** [Optimizing Headscale for 1,000+ Nodes with an Indexed Peer Map](https://engineering.berry-ai.com/optimizing-headscale-for-1-000-nodes-with-an-indexed-peer-map-2d99608294f9)
- **Problem:** Connect 1,000+ edge Vision AI boxes deployed next to cameras behind customer firewalls and NAT to central processing and monitoring servers.
- **Architecture:** Self-hosted **Headscale** in a *hub-and-spoke* topology (edge boxes only talk to central hubs, never to each other).
- **Key Lesson:** At 1,000+ nodes, Headscale's default $O(n^2)$ `netmap` recalculation (comparing every peer against every other peer on each state change) became a CPU bottleneck. Berry AI patched `hscontrol/policy/v2/` with an **Indexed Peer Map** so the control plane builds maps only for `edge ↔ hub` pairs — cutting `netmap` build time at 1,010 nodes from `113 ms` to `718 µs` and allocations from `157.7 MiB` to `1.6 MiB`.
- **Headscale applicability:** Direct self-hosted production proof; also defines the practical ceiling (~250–1,000+ nodes) where sharding or custom indexing becomes necessary.

### 1.2 Instacart — Replacing 8 Legacy VPNs Across AWS & GCP
- **Source:** [How Instacart reduces developer disruptions](https://tailscale.com/customers/instacart)
- **Problem:** A decade of growth left 8 separate legacy VPNs across AWS and GCP. Engineers lost up to 20 minutes/day switching profiles and re-authenticating MFA, generating ~10 IT support tickets/week.
- **Architecture:** Single unified tailnet spanning AWS, GCP, and developer laptops using **subnet routers** (for managed databases like RDS), **exit nodes**, **split-DNS**, and **ACLs** (including HIPAA-isolated delivery environments).
- **Impact:** VPN support tickets dropped to near zero; new developer network onboarding fell to under 1 minute.
- **Headscale applicability:** 100% reproducible on `Headscale 0.29.x` (OIDC + `subnet-router` + `exit-node` + split-DNS + `grants`).

### 1.3 Dexory — ~200 Autonomous Warehouse Robots with Overlapping LANs
- **Source:** [How Dexory secures a global fleet of inventory robots with Tailscale](https://tailscale.com/customers/dexory)
- **Problem:** Manage ~200 warehouse inventory robots (LiDAR + 3D cameras, up to 36 TB/day) operating over unpredictable warehouse Wi-Fi. Every robot used the **exact same internal `10.x.x.x` subnet** for onboard cameras and sensors.
- **Architecture:** Each robot runs a Tailscale agent as a **4via6 subnet router**, translating identical internal IPv4 ranges into unique IPv6 prefixes inside the tailnet, with time-limited ACL access for engineers to pull logs or view live camera feeds.
- **Headscale applicability:** The onboard `subnet-router` + ACL support pattern works on Headscale, but **4via6** for overlapping LANs is a Tailscale SaaS strength (on Headscale, assign non-overlapping CIDRs at build time).

### 1.4 Finter (Norway) — AI Road & Toll Cameras Over 4G/CGNAT
- **Source:** [Finter Customer Story](https://tailscale.com/customers/finter)
- **Problem:** Operate a growing fleet of AI traffic cameras (80 nodes → 2x–3x growth) over 4G cellular modems (CGNAT, dynamic IPs, frequent drops) with a lean ~20-person team.
- **Architecture:** Hub-and-spoke mesh with a central **Ansible** control VM pushing bulk firmware updates and running remote diagnostics over the tailnet without static carrier IPs.
- **Headscale applicability:** 100% reproducible on `Headscale 0.29.x` + regional `derper` relays and single-use `preauthkeys`.

### 1.5 Mercari — 2,000+ Employees & Mobile QA via Managed GCP Exit Nodes
- **Source:** [How Mercari improved accessibility, security, and made VPNs simple](https://tailscale.com/customers/mercari)
- **Problem:** Over 2,000 employees across Japan and the U.S. struggled with legacy VPN drops—especially mobile QA engineers testing apps against internal endpoints and partner/financial APIs requiring static IP allowlists.
- **Architecture:** **Okta** SSO + a pool of **exit nodes on GCP VMs** with static public IPs, governed by device tags and ACLs so authorized engineers and QA testers egress through trusted corporate IPs.
- **Headscale applicability:** 100% reproducible on `Headscale 0.29.x` (OIDC + `tag:exit` + `autogroup:internet` in `grants`).

### 1.6 Ephemeral CI/CD Runners (100–200+ on Headscale) & Bastionless Services (`tsnet` / K8s)
- **Headscale CI/CD fleets:** Public production reports ([r/selfhosted](https://www.reddit.com/r/selfhosted/comments/1ns79kt/headscale_is_amazing/)) describe running 100–200+ concurrent `--ephemeral` GitHub Actions runners on a single Headscale instance (<4s join time, strict `tag:ci` ACLs, automatic cleanup on job exit).
- **Tailscale ecosystem patterns:**
  - **[`tsnet`](https://tailscale.com/docs/features/tsnet):** Go applications embed a tailnet node directly in-process (`srv.ListenTLS()`), obtaining a MagicDNS name and TLS cert with zero host daemon or bastion.
  - **[Kubernetes Operator](https://tailscale.com/docs/kubernetes-operator):** Proxies `kube-apiserver` and maps Tailscale groups to `Impersonate-Group` headers, keeping cluster APIs completely off the public internet.

### Transferability Matrix: Headscale `0.29.x` vs. Tailscale SaaS

| Capability / Case | Self-Hosted `Headscale 0.29.x` | Tailscale SaaS |
|---|---|---|
| Multi-cloud `subnet-router` + split-DNS + `exit-node` (Instacart, Mercari) | Ready out of the box | Ready out of the box |
| 4G/CGNAT IoT + Ansible hub-and-spoke (Finter) | Ready out of the box | Ready out of the box |
| 100–200+ ephemeral CI/CD runners (`--ephemeral`) | Ready out of the box | Ready out of the box |
| Overlapping robot/site LANs (`4via6`) (Dexory) | Use unique CIDRs instead | Native `4via6` |
| K8s `kube-apiserver` `Impersonate-Group` & `tsnet` | Partial / custom | Native Operator + `tsnet` |
| 1,000+ churning nodes on one control plane (Berry AI) | Shard instances or patch `netmap` | Managed scaling |
| OIDC group sync in ACLs/grants | Planned (`v0.33`); manage `groups` in `acl.hujson` | Native |

---

## 2. Reusable Production Scenarios for Headscale 0.29.x

### Scenario A — Managed Egress & Static IP Allowlist (Mercari Pattern)

Route QA, finance, or partner-API traffic through a dedicated `exit-node` VPS with a static public IP while keeping everyone else on direct internet.

```text
QA Laptop (group:qa-egress) ──► exit-vps (tag:exit, 203.0.113.50) ──► Partner / Bank API (IP Allowlist)
```

1. On `exit-vps`, enable `ip_forward=1` (see [Headscale.md](Headscale.md#6-branch-subnets-subnet-router--egress-exit-node)) and run `sudo tailscale set --advertise-exit-node`.
2. Approve `0.0.0.0/0` on the hub: `hs nodes approve-routes --identifier <ID> --routes 0.0.0.0/0` *(on `0.30.x`, approve both `0.0.0.0/0` and `::/0`; configure IPv6 masquerading if routing IPv6)*.
3. Restrict `autogroup:internet` in `acl.hujson` to the specific group:
   ```jsonc
   {
     "tagOwners": {"tag:exit": ["infra@"]},
     "groups": {"group:qa-egress": ["qa@"]},
     "grants": [
       {"src": ["group:qa-egress"], "dst": ["autogroup:internet"], "ip": ["*"]}
     ]
   }
   ```
4. On the QA device: `sudo tailscale set --exit-node=203.0.113.50 --exit-node-allow-lan-access`.

### Scenario B — Private CI/CD Deployments with Ephemeral Runners

Deploy from GitHub Actions or GitLab CI into private servers without opening SSH (`22/tcp`) or deploy APIs to the public internet.

1. Restrict `tag:ci` in `acl.hujson` strictly to the target deploy port:
   ```jsonc
   {
     "tagOwners": {"tag:ci": ["infra@"], "tag:deploy-target": ["infra@"]},
     "grants": [
       {"src": ["tag:ci"], "dst": ["tag:deploy-target"], "ip": ["tcp:22"]}
     ]
   }
   ```
2. Mint a short-lived ephemeral key (`hs preauthkeys create --ephemeral --tags tag:ci --expiration 1h`) and pass it as a protected-environment secret (`TS_AUTHKEY`):
   ```yaml
   - name: Connect to private tailnet
     env:
       TS_AUTHKEY: ${{ secrets.TS_AUTHKEY }}
       TS_HOST: ci-${{ github.run_id }}
     run: |
       . /etc/os-release
       curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.noarmor.gpg" | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
       printf 'deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/%s %s main\n' "${ID}" "${VERSION_CODENAME}" | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
       sudo apt-get update && sudo apt-get install -y tailscale
       trap 'sudo rm -f /run/tailscale-authkey' EXIT
       umask 077 && printf '%s' "$TS_AUTHKEY" | sudo tee /run/tailscale-authkey >/dev/null
       sudo tailscale up --login-server=https://hs.example.com --authkey=file:/run/tailscale-authkey --hostname="$TS_HOST"
   - name: Deploy over tailnet
     run: |
       printf '%s\n' "${{ secrets.DEPLOY_KNOWN_HOSTS }}" > ~/.ssh/known_hosts
       ssh -o StrictHostKeyChecking=yes deploy@100.64.0.20 "systemctl reload app"
   - name: Disconnect ephemeral node
     if: always()
     run: sudo tailscale logout || true
   ```
3. **Guardrail:** never expose reusable `preauthkeys` to untrusted pull-request workflows; scope them to protected branches/environments.

### Scenario C — IoT / Edge Fleet Behind 4G/CGNAT + Ansible (Finter / Berry AI Pattern)

Manage field devices behind cellular CGNAT with zero lateral movement between edge boxes.

```text
Ansible Hub (tag:ops-hub) ──tcp:22──► Edge IoT (tag:edge-iot, 4G/CGNAT) ──tcp:443──► Ingest Server (tag:ingest)
                                          ✕ (no edge-to-edge access)
```

1. Enforce strict hub-and-spoke isolation in `acl.hujson` (never grant `tag:edge-iot` → `tag:edge-iot`):
   ```jsonc
   {
     "tagOwners": {
       "tag:ops-hub": ["infra@"],
       "tag:edge-iot": ["infra@"],
       "tag:ingest": ["infra@"]
     },
     "grants": [
       {"src": ["tag:ops-hub"], "dst": ["tag:edge-iot"], "ip": ["tcp:22"]},
       {"src": ["tag:edge-iot"], "dst": ["tag:ingest"], "ip": ["tcp:443"]}
     ]
   }
   ```
2. Deploy regional standalone `derper` relays (`derp.yaml`, regions `900–999`) close to cellular carriers and assign non-overlapping local CIDRs if any edge box acts as a `subnet-router`.
3. **Scaling note:** monitor hub CPU for `netmap` recalculations; beyond ~250–500 churning nodes or approaching 1,000 nodes, shard fleets across separate Headscale instances.

### Scenario D — Multi-Cloud Bridging to Managed Services (Instacart Pattern)

Bridge AWS/GCP private VPCs and managed databases (e.g., RDS) without installing Tailscale on managed services or managing VPC peering:

- Deploy an **HA pair of `subnet-router` nodes** (`tag:router`, `--accept-routes=false` on both routers) inside each cloud VPC advertising the private VPC/RDS CIDR (`10.20.0.0/16`).
- Pair with internal split-DNS (`intra.example.com`) so developers reach `db.intra.example.com` seamlessly from any laptop.
- Full `subnet-router`, `ethtool` UDP GRO, and HA failover details: [Headscale.md §6](Headscale.md#6-branch-subnets-subnet-router--egress-exit-node).
