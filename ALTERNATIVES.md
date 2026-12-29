# Open-Source Self-Hosted Alternatives to Tailscale + Headscale

🌐 **English** · [Русская версия](ru/ALTERNATIVES.md)

Concise comparison of **Tailscale + Headscale** against open-source self-hosted virtual networks and P2P mesh overlays—covering both **homelab** and **corporate production**, plus real-world deployment case studies. Unfamiliar networking or Zero-Trust terms are explained in [GLOSSARY.md](GLOSSARY.md).

---

## 1. Comparison Matrix: Tailscale + Headscale vs. Open-Source Self-Hosted Alternatives

| Project | License / Lang | Data Plane | Control & Discovery | NAT Traversal / Relay | ACLs, Identity & UI | Best Fit |
|---|---|---|---|---|---|---|
| [**Tailscale + Headscale**](https://github.com/juanfont/headscale) | `BSD-3-Clause` · Go | WireGuard (L3) | Single control-plane hub (`Headscale`) | STUN + embedded/standalone DERP | HuJSON `grants` + OIDC; optional Headplane UI | Polished mobile/desktop UX, 3–250+ nodes, single-binary hub |
| [**NetBird**](https://github.com/netbirdio/netbird) | Client `BSD-3-Clause`, Server `AGPLv3` · Go | WireGuard (L3) | Management + Signal + IdP | WebRTC ICE/STUN/TURN + Relays | Built-in Web UI, OIDC groups, Device Posture, multi-tenant | Teams wanting built-in UI, OIDC group sync & posture |
| [**Nebula**](https://github.com/slackhq/nebula) | `MIT` · Go | Noise Protocol (L3) | Decentralized CA + stateless Lighthouses | UDP hole-punching + optional relays | Cert-embedded security groups + host firewalls; no central SPOF | Massive server fleets (10k–100k+ hosts), zero control SPOF |
| [**Netmaker**](https://github.com/gravitl/netmaker) | CE `SSPL` / Pro · Go | Kernel WireGuard (L3) | Centralized server + `netclient` | UDP hole-punching + relay | Built-in UI & ACLs (advanced enterprise features in Pro) | Peak kernel WireGuard throughput across clouds/VPCs |
| [**ZeroTier**](https://github.com/zerotier/ZeroTierOne) | Core `MPL-2.0`, Controller `BSL 1.1` · C++ | Custom Salsa20 (**L2 Ethernet + L3 IP**) | Hybrid P2P + Root/Moon servers (`ztnet` UI) | Strong UDP hole-punching + roots | Cryptographic node IDs + flow rules; supports broadcast/ARP | L2 bridging, mDNS/LAN gaming, multi-cloud L2 |
| [**OpenZiti**](https://github.com/openziti/ziti) | `Apache-2.0` · Go | Custom TLS smart routing (**L3 & L7**) | Controller + Edge Routers + SDKs | Outbound-only Edge Routers | "Dark Services" (zero open ports), enterprise PKI, app SDKs | Application-embedded Zero Trust & dark bastions |
| [**Yggdrasil (`yggdrasil-go`)**](https://github.com/yggdrasil-network/yggdrasil-go) | `LGPL-3.0` + exc. · Go | E2E encrypted **IPv6 (`200::/7`)** | Serverless P2P spanning tree | TCP/TLS peering + local multicast | Ed25519 crypto-derived IPs; `AllowedPublicKeys`; alpha/beta | Offline-first meshes, distributed storage, resilient IPv6 |
| [**EasyTier**](https://github.com/EasyTier/EasyTier) | `LGPL-3.0` · Rust | WireGuard / Rust mesh (L3) | Decentralized P2P (no mandatory server) | **UDP, TCP, QUIC, WebSocket** | Lightweight CLI/config, OpenWrt friendly | Homelabs & edge behind hard CGNAT / UDP throttling |
| [**tinc**](https://github.com/gsliepen/tinc) | `GPL-2.0+` · C | OpenSSL/TLS/AES (**L2 or L3**) | Serverless decentralized full mesh | Direct P2P + automatic multi-hop | Per-host key files (manual key distribution at scale) | Unattended Linux multi-DC overlays (25+ years mature) |
| **Raw WireGuard (`wg-quick` / `wg-easy`)** | `GPL-2.0` · Kernel | Kernel WireGuard (L3) | Static configs / simple web UI | None (requires static endpoint) | Manual `AllowedIPs` + host firewall | 3–5 static VPS with public IPs |

---

## 2. Home / Homelab vs. Corporate Production: Selection Guide

- **Homelab & Small Teams (3–50 nodes):**
  - Best mobile/desktop UX + single lightweight hub binary → **Tailscale + Headscale**.
  - Built-in Web UI + OIDC + Posture out of the box (more containers) → **NetBird**.
  - Zero central server, hard CGNAT/UDP throttling, OpenWrt routers → **EasyTier** or **Yggdrasil** (IPv6-only, local multicast).
  - Need L2 broadcast, mDNS, or LAN gaming → **ZeroTier** (or **tinc** switch mode).
  - 3–5 static VPS with public IPs → **Raw WireGuard**.

- **Corporate Production (50–100,000+ nodes):**
  - 50–250 nodes, data sovereignty, simple single-binary hub, strong Tailscale clients → **Tailscale + Headscale**.
  - Built-in Web UI, OIDC group sync, Device Posture, self-hosted MSP management → **NetBird**.
  - Massive server fleets (10k–100k+ hosts), zero control-plane SPOF, CA-signed identity → **Nebula**.
  - Peak kernel WireGuard throughput between cloud VPCs → **Netmaker** *(verify SSPL/Pro licensing)*.
  - Zero-port "Dark Services" & app-embedded L7 Zero Trust → **OpenZiti**.
  - Cross-cloud L2 extension / factory floors → **ZeroTier** *(verify BSL 1.1 commercial licensing)*.
  - Offline-first / backbone-resilient decentralized IPv6 fabric → **Yggdrasil** *(strictly isolate via `AllowedPublicKeys`)*.

---

## 3. Architectural Differences: Coordinated Mesh vs. Serverless P2P (`Yggdrasil`, `EasyTier`, `tinc`)

1. **Addressing:** Headscale assigns `100.64.0.0/10` from a central DB; **Yggdrasil** derives a location-independent `200::/7` IPv6 address directly from each node's Ed25519 public key (zero IPAM, survives ISP changes).
2. **Routing & Offline Survival:** Headscale uses direct P2P + DERP relays; **Yggdrasil** and **tinc** route multi-hop through peers—Yggdrasil can even sustain local communication over Wi-Fi/Ethernet multicast when the internet is completely down.
3. **Revocation & Employee Offboarding:** Headscale revokes a lost laptop instantly (`hs nodes expire` + OIDC); pure P2P meshes rely on distributed per-host key lists (`AllowedPublicKeys` / host files), which are harder to revoke across hundreds of nodes.
4. **Public Mesh & Metadata Risk:** Connecting **Yggdrasil** to the global public network routes encrypted transit traffic for third parties and exposes timing/volume metadata. Private deployments **must** drop public bootstrap peers and restrict peering via `AllowedPublicKeys`.
5. **Maturity & Mobile Ergonomics:** Tailscale and NetBird ship polished iOS/Android/MDM clients; Yggdrasil (`alpha/beta`), `tinc`, and `EasyTier` trade MDM/SSO ergonomics for autonomy and transport resilience.

---

## 4. Detailed Profiles of Key Solutions: Positioning, Features, Pros & Cons

### 4.1 Tailscale + Headscale
- **Positioning:** Minimalist, single-binary self-hosted control plane paired with Tailscale's polished WireGuard clients.
- **Key features:** Embedded DERP + STUN, MagicDNS + split-DNS, `subnet-router` & `exit-node`, HuJSON `grants` + `"tests"`, OIDC auth, optional Headplane Web UI.
- **Pros:** Very low hub footprint (~50–100 MB RAM), best-in-class mobile/desktop UX, `BSD-3-Clause` license, clean CLI & API.
- **Cons & limits:** No built-in Web UI without Headplane; no active-active HA; lacks Device Posture, `Tailnet Lock`, `4via6`, and domain App Connectors; OIDC group sync pending `v0.33`; $O(n^2)$ `netmap` ceiling around ~250–1,000+ churning nodes.

### 4.2 NetBird
- **Positioning:** All-in-one self-hosted WireGuard Zero-Trust platform aiming for feature parity with commercial SaaS.
- **Key features:** Built-in Web UI, OIDC group sync, Device Posture checks, MSP multi-tenancy, WebRTC ICE/STUN/TURN + Relays, built-in reverse proxy.
- **Pros:** Complete management & SSO/posture experience out of the box; strong fit for MSPs and IT teams wanting a full admin console.
- **Cons & limits:** Heavier multi-component control plane (Management, Signal, Relay, IdP, PostgreSQL); server components licensed under `AGPLv3`; more moving parts to upgrade than Headscale.

### 4.3 Nebula (`slackhq/nebula`)
- **Positioning:** Battle-tested decentralized overlay built by Slack for massive server fleets without a central control-plane SPOF.
- **Key features:** Noise Protocol encryption, internal CA certificates carrying security groups, stateless Lighthouses for discovery, host-enforced firewalls.
- **Pros:** Proven at 50,000–100,000+ hosts; zero central SPOF (Lighthouses are stateless); `MIT` license.
- **Cons & limits:** No built-in Web UI, OIDC/SSO, or automated key rotation in OSS (unless using commercial Defined Networking); weaker mobile/roaming ergonomics than Tailscale.

### 4.4 ZeroTier
- **Positioning:** Hybrid P2P virtual **Layer 2 Ethernet + Layer 3 IP** switch for cross-cloud and industrial networks.
- **Key features:** Native L2 broadcast/multicast/ARP/mDNS, custom Salsa20 encryption, strong UDP hole-punching, custom Root/Moon servers, self-hosted `ztnet` UI.
- **Pros:** Unmatched for L2-dependent apps, mDNS, and unifying cloud/factory LANs; mature cross-platform clients.
- **Cons & limits:** Commercial/controller code under `BSL 1.1` / `nonfree` (check licensing for business use); L2 broadcast chatter can waste WAN bandwidth if unfiltered; custom crypto instead of kernel WireGuard.

### 4.5 OpenZiti
- **Positioning:** Application-embedded L3/L7 Zero-Trust fabric for "Dark Services" with zero open inbound ports.
- **Key features:** Controller + Edge Routers + Tunnelers + language SDKs, enterprise PKI, L7 service routing, `Apache-2.0` license.
- **Pros:** Eliminates listening ports on servers and bastions; embeds Zero Trust directly inside application code.
- **Cons & limits:** Highest operational and architectural complexity (Controller, Edge Routers, PKI, Tunnelers); overkill for standard office LAN bridging or homelabs.

### 4.6 Yggdrasil (`yggdrasil-go`)
- **Positioning:** Serverless, end-to-end encrypted **IPv6 (`200::/7`)** compact-routing mesh for resilient decentralized networks.
- **Key features:** Ed25519 crypto-derived location-independent IPs, spanning-tree multi-hop routing, offline local multicast peering (`MulticastInterfaces`), `LGPL-3.0`.
- **Pros:** Zero central server or IPAM; survives total internet/ISP backbone outages over local Wi-Fi/Ethernet; works on OpenWrt/VyOS.
- **Cons & limits:** IPv6-only; officially `alpha/beta`; no centralized OIDC or instant laptop revocation; connecting to public bootstrap peers routes third-party transit traffic and exposes timing/volume metadata unless isolated via `AllowedPublicKeys`.

### 4.7 EasyTier
- **Positioning:** Lightweight Rust decentralized P2P mesh engineered to punch through hard CGNAT and hostile networks.
- **Key features:** Zero mandatory central server, WireGuard support, multi-transport NAT traversal (**UDP, TCP, QUIC, WebSocket**), `LGPL-3.0`.
- **Pros:** Excels where UDP is throttled or blocked; tiny footprint for OpenWrt, edge boxes, and homelabs.
- **Cons & limits:** Younger ecosystem; lacks enterprise SSO/OIDC, MDM/Device Posture, and centralized compliance auditing.

---

## 5. Real-World Deployments & Case Studies of Alternative Projects

- **Nebula — Slack (50,000–100,000+ production hosts):** Replaced cross-cloud IPsec tunnels with CA-certified hosts, independent Lighthouses (no SPOF), and distributed host firewalls; led to Defined Networking ([Slack Engineering](https://slack.engineering/introducing-nebula-the-open-source-global-overlay-network-from-slack/)).
- **Netmaker — Headout & Elabram:** Headout replaced AWS VPC peering with a kernel WireGuard mesh across regions; Elabram replaced Azure VPN/OpenVPN for finance teams running heavy desktop DB apps (`Accurate`); APEX Analytix used it for Kubernetes-native meshes ([Netmaker Case Studies](https://www.netmaker.io/case-studies), [Elabram Case Study](https://www.netmaker.io/case-studies/elabram-case-study)).
- **NetBird — MSP Multi-Tenancy & Multi-Cloud AI:** Self-hosted Management + Signal + Relay stacks on PostgreSQL + OIDC (Keycloak/Authentik/Entra ID) + HA routing peers + CrowdSec hardening ([NetBird MSP](https://netbird.io/use-cases/msp), [Multi-Cloud AI](https://docs.netbird.io/use-cases/cloud/distributed-multi-cloud-ai)).
- **ZeroTier — Multi-Cloud & Industrial IoT L2:** Unifying AWS/GCP/Azure and factory floors as a virtual L2 switch with cryptographic role segmentation for PCI-DSS/HIPAA ([ZeroTier Multi-Cloud](https://www.zerotier.com/blog/tame-multi-cloud-chaos-with-mesh-networking/)).
- **OpenZiti — Dark Bastions & Hybrid Cloud M2M:** Eliminating public listening ports on jump boxes and securing Azure OpenAI ↔ on-prem traffic via embedded SDKs and enterprise PKI ([OpenZiti Azure OpenAI](https://blog.openziti.io/securing-azure-openai-applications-with-openziti)).
- **Yggdrasil (`yggdrasil-go`) — Distributed S3 (`Garage`), OpenWrt Meshes & Academic Studies:**
  - Cluster peering for distributed object storage (*Garage* S3) across providers using stable, location-independent `200::/7` crypto-IPv6 ([JunkMesh Architecture](https://junkmesh.com/architecture/network/)).
  - Community wireless/wired meshes on OpenWrt, EdgeRouter, and VyOS using zero-config local multicast (`MulticastInterfaces`).
  - Academic simulations (`Meshnet-Lab` / `CEUR-WS`) showing compact spanning-tree routing outperforming OLSR/Babel on hop-limit scalability and ISP-collapse resilience ([CEUR-WS Paper](https://ceur-ws.org/Vol-3790/paper10.pdf)).
- **EasyTier — Multi-ISP Homelabs & Edge Clusters Behind Hard CGNAT:** Uniting residential fiber, OpenWrt routers, and VPS nodes (Nomad/Consul/TiKV) with zero central server and UDP/TCP/QUIC/WebSocket fallback ([EasyTier Write-up](https://www.codemoomoo.dev/blog/EasyTier.md)).
- **tinc — Multi-Datacenter Linux Overlays:** Battle-tested direct P2P shortcuts with automatic multi-hop failover across regions without a central hub, complementing community mesh initiatives alongside Freifunk/B.A.T.M.A.N.-adv.
