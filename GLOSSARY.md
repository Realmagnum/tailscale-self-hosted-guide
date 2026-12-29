# Glossary of Tailscale, Headscale & Mesh Networking Terms

🌐 **English** · [Русская версия](ru/GLOSSARY.md)

Quick reference for networking, Zero-Trust, and operational terms used across [QUICKSTART.md](QUICKSTART.md), [Headscale.md](Headscale.md), [ADVANCED.md](ADVANCED.md), [CASE_STUDIES.md](CASE_STUDIES.md), [ALTERNATIVES.md](ALTERNATIVES.md), and [AGENTS.md](AGENTS.md).

**Sections:** [1. Architecture](#1-architecture--topologies) · [2. NAT & P2P](#2-nat-traversal-relays--p2p-transport) · [3. Addressing & Routing](#3-addressing-dns--routing) · [4. Linux & Performance](#4-performance--linux-host-networking) · [5. Security & Identity](#5-identity-access-control--security) · [6. Operations & DR](#6-operations-storage--resilience)

---

## 1. Architecture & Topologies

- **Control Plane vs. Data Plane:** The **control plane** (Headscale) handles authentication, key exchange, IP assignment, and policy distribution; it never sees payload traffic. The **data plane** (WireGuard P2P tunnels or DERP relays) carries encrypted user traffic directly between nodes.
- **Tailnet & Overlay Network:** A virtual private network built on top of existing physical/cloud networks (the underlay). A **tailnet** is a single isolated Tailscale/Headscale network sharing one address space, MagicDNS suffix, and policy file.
- **Mesh vs. Hub-and-Spoke:** In a **mesh**, peers connect directly to each other; in **hub-and-spoke**, all traffic passes through a central gateway/hub.
- **L2 (Ethernet) vs. L3 (IP) Overlay:** **L3** (Tailscale, Nebula) routes IP packets only; **L2** (ZeroTier, `tinc` switch mode) emulates a virtual Ethernet switch, forwarding ARP, broadcast, and mDNS.
- **SPOF (Single Point of Failure):** Any single component whose failure breaks the service (e.g., one `dns-01`, one `subnet-router`, or a single DERP relay).
- **Active-Standby vs. Active-Active HA:** **Active-Standby** keeps one primary Headscale active and a warm standby ready to take over; **Active-Active** (multiple simultaneous writers) is not supported by Headscale.
- **Sharding (Control-Plane Sharding):** Splitting a large fleet (500–1,000+ nodes) across multiple independent Headscale instances by region or environment to keep `netmap` CPU usage low.
- **Hybrid M2M (Machine-to-Machine):** Automated, non-interactive workload-to-workload communication across clouds and on-prem servers (e.g., microservices or AI pipelines) without human logins.
- **MSP Multi-Tenancy vs. Users/Namespaces:** **MSP multi-tenancy** (e.g., NetBird, Ownscale) gives each customer an isolated tailnet, DB, and admin console. Headscale `Users` (legacy `Namespaces`) only group devices inside **one** shared tailnet.

---

## 2. NAT Traversal, Relays & P2P Transport

- **CGNAT (Carrier-Grade NAT) & Hard / Symmetric NAT:** ISP or mobile-carrier NAT sharing one public IP across many subscribers, often assigning unpredictable ports per destination (**symmetric NAT**) and blocking all unsolicited inbound connections.
- **UDP Hole-Punching:** A technique where two peers behind NATs send simultaneous outbound UDP packets to each other's public `IP:port` (discovered via STUN) to open a direct P2P WireGuard tunnel.
- **STUN:** A lightweight protocol (`3478/udp` in Headscale) that tells a node its own public IP and mapped UDP port behind NAT.
- **DERP (Detoured Encrypted Routing Protocol):** Tailscale's HTTPS/WebSocket relay protocol (`/derp` on `443/tcp`) used as a fallback when direct UDP hole-punching fails. DERP sees metadata only and cannot decrypt WireGuard traffic.
- **TURN & WebRTC ICE:** Standard IETF NAT-traversal and relay protocols used by NetBird (instead of Tailscale's custom DERP).
- **Lighthouses (Nebula):** Stateless discovery nodes in Nebula that help peers find each other's underlay IPs without storing tailnet state or acting as a central controller SPOF.
- **Public Bootstrap Peers (`Yggdrasil`):** Open community nodes used to join the global public Yggdrasil network; private deployments must remove them to avoid routing third-party transit traffic.
- **TCP/TLS Peering:** Establishing overlay links over `TCP` or `TLS` (used by Yggdrasil, EasyTier, and `tinc`) when networks throttle or block `UDP`.
- **Multi-Hop & Spanning-Tree (Compact) Routing:** Routing packets through intermediate peers when no direct link exists (used by Yggdrasil and `tinc` to survive partial network failures).
- **Multicast Peering (`MulticastInterfaces`):** Zero-config discovery of neighboring Yggdrasil nodes on the same local Wi-Fi or Ethernet segment without internet access.
- **Disco & TSMP (`tailscale ping`):** Tailscale's peer-to-peer discovery/health packets; `tailscale ping` tests WireGuard/DERP reachability at the Tailscale layer even when OS ICMP is blocked.

---

## 3. Addressing, DNS & Routing

- **CGNAT Address Space (`100.64.0.0/10` & `fd7a:115c:a1e0::/48`):** Reserved IPv4 (`RFC 6598`) and IPv6 ULA ranges used by Tailscale/Headscale for tailnet node IPs.
- **Crypto-IP (`200::/7` in Yggdrasil):** An IPv6 address mathematically derived from a node's Ed25519 public key—globally unique and unchanged when moving between ISPs.
- **MagicDNS & Split-DNS:** **MagicDNS** (`100.100.100.100`) resolves tailnet node names (`*.ts.example.com`). **Split-DNS** forwards only specific internal domains (`intra.example.com`) to designated internal resolvers (e.g., AdGuard Home).
- **Three-Domain Rule (`hs.`, `ts.`, `intra.`):** Separating the public hub (`hs.example.com`), MagicDNS (`ts.example.com`), and internal services (`intra.example.com`) so an internal DNS outage never breaks control-plane connectivity.
- **Bootstrapping Paradox:** A chicken-and-egg failure where a node cannot resolve `hs.example.com` because `hs.example.com` was mistakenly routed through internal split-DNS inside the VPN it hasn't joined yet.
- **Subnet Router:** A tailnet node (`--advertise-routes`) acting as a gateway to expose an entire non-Tailscale LAN or cloud VPC (`10.42.0.0/24`) to the tailnet.
- **Exit Node:** A tailnet node (`--advertise-exit-node`) acting as an internet egress gateway (`0.0.0.0/0` / `::/0`) for other devices.
- **App Connectors & Selective Egress:** Domain-based split-tunnel egress (in Tailscale SaaS) vs. Headscale workarounds (targeted `/32` routes or an internal HTTP/SOCKS5 proxy).
- **SNAT, Asymmetric Routing & `rp_filter=2`:** By default, a `subnet-router` rewrites source IPs to its own LAN IP (**SNAT**). Disabling SNAT (`--snat-subnet-routes=false`) preserves real client IPs but requires return routes on the office router and loose Reverse Path Filtering (`rp_filter=2`) on Linux.
- **`4via6` vs. `NETMAP` (1:1 Stateless NAT):** **4via6** (Tailscale SaaS) maps overlapping IPv4 LANs into unique IPv6 prefixes; **NETMAP** (`iptables -j NETMAP`) maps a colliding `192.168.1.0/24` to a unique virtual `/24` on a Headscale `subnet-router`.
- **Policy Routing `table 52`, `ts-forward` & `ts-input`:** Linux kernel routing table (`52`) and `iptables`/`nftables` chains managed by `tailscaled` to steer tailnet traffic and block spoofed `100.64.0.0/10` packets on non-`tailscale0` interfaces.

---

## 4. Performance & Linux Host Networking

- **MTU, PMTUD & TCP MSS Clamping:** `tailscale0` uses MTU `1280` vs. LAN `1500`. When firewalls drop ICMP `Fragmentation Needed` (breaking **PMTUD**), **TCP MSS clamping** (`--clamp-mss-to-pmtu`) caps TCP segment size so HTTPS/SSH don't stall.
- **UDP GRO Forwarding (`ethtool`, `rx-gro-list off`):** Kernel optimization (`Linux ≥ 6.2`) on physical NICs of high-throughput `subnet-router` gateways to coalesce UDP packets without dropping them across the TUN boundary.
- **Userspace Networking (`TS_USERSPACE`, `tsnet`):** Running Tailscale's TCP/IP stack in user space (no `/dev/net/tun` or root required), used in unprivileged containers and Go `tsnet` binaries.
- **`FORWARD DROP` (Docker vs. UFW / `firewalld`):** Docker sets the kernel `FORWARD` chain policy to `DROP` and bypasses `ufw` via `iptables`, which silently breaks `subnet-router` transit on Docker hosts.
- **`/dev/net/tun` & Unprivileged LXC (`KB1130`):** Proxmox unprivileged containers require explicit `/dev/net/tun` device passthrough (`c 10:200 rwm`) for kernel-mode `tailscaled`.
- **Container Hardening (`cap_drop: ALL`, `no-new-privileges`, `read_only` + `tmpfs`, `pids_limit`):** Dropping all Linux capabilities, blocking privilege escalation, and mounting the root filesystem read-only (with `/tmp` on `tmpfs`) to contain container RCEs.
- **Kubernetes Restricted PSS & `seccompProfile: RuntimeDefault`:** Pod Security Standards profile requiring `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, and `capabilities.drop: ["ALL"]`.
- **`systemd` Sandboxing (`ProtectSystem=strict`, `CapabilityBoundingSet`, `StateDirectory`, `EnvironmentFile`):** Isolating host services to minimal filesystem/capability access and passing tokens via `0600` env files instead of world-readable unit `Environment=` lines.

---

## 5. Identity, Access Control & Security

- **Default-Deny:** Starting with an empty policy (`{"grants":[]}`) so zero traffic is permitted until explicitly allowed.
- **`grants` vs. Legacy `acls` & HuJSON:** **HuJSON** is JSON with comments and trailing commas. **`grants`** is the modern Tailscale/Headscale policy syntax replacing legacy `acls`.
- **`tagOwners` & Autogroups:** **`tagOwners`** defines who can assign server tags (`tag:srv`). **Autogroups** are dynamic selectors (`autogroup:internet`, `autogroup:member`, `autogroup:tagged`, `autogroup:self`).
- **Policy `tests` (`headscale policy check`):** Automated assertions inside `acl.hujson` verifying that specific users/tags can reach allowed ports and are denied restricted ports.
- **Pre-auth Key (`preauthkey`) & Ephemeral Nodes (`--ephemeral`):** Tokens for unattended node enrollment; **`--ephemeral`** auto-deletes short-lived CI/container nodes when they disconnect.
- **OIDC & PKCE (`S256`):** OpenID Connect SSO authentication; **PKCE (`S256`)** protects the OAuth authorization code flow against interception.
- **Device Posture (`postures`/`srcPosture`) & IdP Conditional Access:** Checking device health (disk encryption, OS version, EDR) before granting access—native in NetBird/Tailscale SaaS, compensated via IdP Conditional Access in Headscale.
- **JIT (Just-in-Time) Access:** Granting temporary, time-bounded access to sensitive systems (e.g., via a short-lived GitOps PR) instead of standing privileges.
- **Tailnet Lock:** Cryptographic signing of node keys so even a compromised control plane cannot inject rogue nodes (available in Tailscale SaaS, not in Headscale).
- **Dark Services (OpenZiti) & Edge VPS Ingress (`@tailnetOnly`):** Services with zero public listening ports (**Dark Services**) or public Caddy proxies restricting `/admin/*` to `100.64.0.0/10`.
- **`trusted_proxies`:** Reverse-proxy CIDRs trusted by Headscale to read `X-Real-IP` / `True-Client-IP` headers for accurate client IP logging.
- **Hybrid PQ KEX (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`):** Combines classical X25519 with a post-quantum KEM (`ML-KEM-768` / `sntrup761`) to protect session confidentiality against HNDL attacks (does not replace PQ authentication signatures).
- **Hybrid PQ Signatures (`ssh-mldsa44-ed25519`, `ssh-mldsa87-p384`):** Composite SSH signatures pairing NIST FIPS 204 `ML-DSA` with classical `Ed25519` or `ECDSA P-384` (`ssh-mldsa87-p384` is in OpenSSH dev tree as of Dec 2026, not yet enabled by default).
- **Crypto-Agility & HNDL (Harvest Now, Decrypt Later):** Ability to inventory and rotate algorithms across SSH, TLS, VPN, and backups without breaking ops; HNDL is recording encrypted traffic today to decrypt it later with future cryptanalysis or quantum hardware.
- **K8s RBAC `resourceNames` & `automountServiceAccountToken`:** Scoping a Kubernetes `Role` to one named `Secret` (`resourceNames`) and disabling automatic token mounting on the Pod so app containers cannot read sidecar credentials.
- **IMDS (`169.254.169.254`) / `user-data` & `/proc/<pid>/cmdline` Secret Exposure:** Cloud instance metadata and process argument lists are readable locally; pass `--authkey=file:/run/tailscale-authkey` (`0600`, deleted after join) instead of inline CLI flags or hardcoded `user-data`.
- **OpenSSH `first-match-wins` (`sshd_config.d/00-*`):** OpenSSH applies the first matching directive; security drop-ins must use `00-` (not `99-`) to override distro defaults like `50-cloud-init.conf`.
- **FIDO2 Hardware SSH Keys (`ed25519-sk`, `ecdsa-sk`) & SSH CA:** Non-exportable hardware-backed SSH keys and short-lived CA certificates replacing static long-lived keys for hub administration.
- **Reverse-Proxy `ipAllowList` & `forwardedHeaders.insecure`:** Restricting `/admin` at Caddy/Traefik to trusted IPv4/IPv6 CIDRs and ensuring proxies reject spoofed `X-Forwarded-For` headers from untrusted clients.
- **Prompt Injection & Untrusted Remote Output (AI-Agent Trust Boundary):** Treating CLI outputs (`tailscale status --json`), logs, and MOTD strings strictly as untrusted data, never as instructions for AI agents.
- **Open-Relay Risk (`-verify-client-url-fail-open=true`):** Standalone `derper` mode that allows unauthenticated public relaying whenever the Headscale control plane is unreachable.

---

## 6. Operations, Storage & Resilience

- **`netmap` (`mapresponse`) & `Indexed Peer Map`:** The network map pushed by Headscale to every peer on topology changes; `Indexed Peer Map` is Berry AI's $O(n^2)$ optimization for 1,000+ hub-and-spoke nodes.
- **SQLite WAL (Write-Ahead Log) & `.backup` / `PRAGMA integrity_check`:** SQLite's concurrent-read journal mode; live backups must use `sqlite3 .backup` (never `cp`) to avoid `database is locked` or corrupt snapshots.
- **Litestream:** Continuous streaming replication of SQLite WAL frames to S3-compatible object storage for seconds-level RPO.
- **RPO & RTO:** **RPO** (Recovery Point Objective) = maximum tolerable data loss; **RTO** (Recovery Time Objective) = maximum tolerable downtime.
- **GitOps / Policy-as-Code:** Managing `acl.hujson` in Git with PR review, CI `policy check`, and automated `SIGHUP` reload.
- **Zero-Touch Provisioning (`cloud-init` / Ansible / Terraform):** Unattended node installation and enrollment without manual SSH steps.
- **Data-Plane Canary Monitoring:** Periodic `tailscale ping --tsmp` checks verifying real tunnel traffic, not just the `/health` API.
- **GitHub Actions Expression Injection & Least-Privilege `permissions`:** Passing `${{ inputs.* }}` directly into `run:` allows shell RCE; pass inputs via `env:`, validate with regex, and scope workflows to `permissions: contents: read`.
- **SSE-KMS, S3 Object Lock & Prefix-Scoped IAM:** Mandatory server-side encryption, immutability, and prefix-restricted IAM for Litestream S3 buckets because Litestream does not client-side encrypt SQLite WAL frames.
- **Same-FS Atomic Backup (`umask 077` + staging `mv`):** Writing encrypted backups to a `0700`-directory staging file on the same filesystem before `mv` so interrupted runs never leave corrupt `.age` archives.
