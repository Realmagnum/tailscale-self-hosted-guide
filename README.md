# Self-Hosted Tailscale on Headscale

[![Languages: EN | RU](https://img.shields.io/badge/Languages-English_%7C_%D0%A0%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9-blue.svg)](README_RU.md)
[![Headscale: 0.29.x](https://img.shields.io/badge/Headscale-0.29.9-green.svg)](Headscale.md)
[![Headplane: 0.8.x](https://img.shields.io/badge/Headplane-0.8.3-green.svg)](Headscale.md)
[![Tailscale: stable](https://img.shields.io/badge/Tailscale-stable-blue.svg)](Headscale.md)
[![CI](https://github.com/Realmagnum/tailscale-self-hosted-guide/actions/workflows/validate.yml/badge.svg)](https://github.com/Realmagnum/tailscale-self-hosted-guide/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

🌐 **English** · [Русская версия](README_RU.md)

Practical deployment and operations guide for running a self-hosted **Headscale + Tailscale** private network across offices, data centers, and remote workstations — with internal HTTPS services on your own subdomain, embedded or multi-region DERP relays, subnet routing, security hardening, and AI-agent automation.

## Applicability & Scaling in Production

The same architecture scales from a 3-node homelab or office pilot to multi-cloud engineering teams and 1,000+ edge devices:

| Case | Scale | Core Problem Solved | Architecture Pattern |
|---|---|---|---|
| [**Berry AI**](https://engineering.berry-ai.com/optimizing-headscale-for-1-000-nodes-with-an-indexed-peer-map-2d99608294f9) | 1,000+ Edge Vision AI boxes | Connecting devices behind customer NATs | Self-hosted **Headscale** hub-and-spoke + `Indexed Peer Map` |
| [**Instacart**](https://tailscale.com/customers/instacart) | Multi-cloud (AWS + GCP) | Replaced 8 legacy VPNs; tickets near zero | `subnet-router` (RDS/VPC), `exit-node`, split-DNS, HIPAA ACLs |
| [**Dexory**](https://tailscale.com/customers/dexory) | ~200 warehouse robots | Identical `10.x.x.x` LANs on every robot | `4via6` subnet routing + time-limited ACL access |
| [**Finter**](https://tailscale.com/customers/finter) | 80 → 200+ AI road cameras | Fleet ops over unstable 4G/CGNAT | Hub-and-spoke mesh + central **Ansible** VM |
| [**Mercari**](https://tailscale.com/customers/mercari) | 2,000+ staff & mobile QA | Static IP allowlist for partner/bank APIs | **Okta** SSO + managed GCP `exit-node` pool |
| [**CI/CD**](https://www.reddit.com/r/selfhosted/comments/1ns79kt/headscale_is_amazing/) & [`tsnet`](https://tailscale.com/docs/features/tsnet) / [K8s](https://tailscale.com/docs/kubernetes-operator) | 100–200+ runners | Private deploys without public SSH/API | `--ephemeral` `tag:ci` runners; `tsnet` / K8s Operator |

See [CASE_STUDIES.md](CASE_STUDIES.md) for full details and [reusable Headscale `0.29.x` scenarios](CASE_STUDIES.md#2-reusable-production-scenarios-for-headscale-029x) (Managed Egress, Ephemeral CI/CD, 4G/CGNAT IoT + Ansible, Multi-Cloud Bridging).

## Documents

Three self-contained progressive tracks: **Track 1 (Quickstart)** → **Track 2 (Core Production)** → **Track 3 (Advanced & Scale)**, plus **Case Studies** and **AI-Agent Runbook**.

| Document | Purpose |
|---|---|
| [QUICKSTART.md](QUICKSTART.md) | **Track 1** — 30–60 min baseline blueprint: 1 hub VPS + 1 endpoint + 1 office subnet router |
| [Headscale.md](Headscale.md) | **Track 2** — Self-contained core production guide: DNS, OIDC, branches, Headplane, security, `age` backups, and troubleshooting |
| [ADVANCED.md](ADVANCED.md) | **Track 3** — Edge VPS, non-SNAT site-to-site, GitOps/`tests`, IaC, K8s/`tsnet`, Prometheus/audit, Litestream/HA, multi-tenancy, 1,000+ scale & `0.30.x` |
| [CASE_STUDIES.md](CASE_STUDIES.md) | Real-world production case studies (1,000+ nodes) and reusable `Headscale 0.29.x` scenario blueprints |
| [ALTERNATIVES.md](ALTERNATIVES.md) | Concise comparison with open-source self-hosted alternatives (`NetBird`, `Nebula`, `ZeroTier`, `OpenZiti`, `Yggdrasil`, `EasyTier`, `tinc`) & case studies |
| [GLOSSARY.md](GLOSSARY.md) | Repo-wide glossary of Tailscale, Headscale, NAT traversal, Zero-Trust, and mesh networking terms |
| [AGENTS.md](AGENTS.md) | Operational runbook for AI agents: intake questionnaire, deployment plan format, phased rollout gates, and rollback |
| [CHANGELOG.md](CHANGELOG.md) | Release and revision history |

## Ecosystem & Projects

| Project | Links | Role |
|---|---|---|
| **Tailscale** | [tailscale.com](https://tailscale.com/) · [GitHub](https://github.com/tailscale/tailscale) | WireGuard-based mesh VPN client installed on servers, laptops, and phones; builds direct P2P tunnels and handles NAT traversal. |
| **Headscale** | [headscale.net](https://headscale.net/) · [GitHub](https://github.com/juanfont/headscale) | Open-source self-hosted control plane replacing Tailscale Inc.'s coordination server for a single tailnet (keys, netmap, MagicDNS, grants, embedded DERP). |
| **Headplane** | [headplane.net](https://headplane.net/) · [GitHub](https://github.com/tale/headplane) | Optional web UI over the Headscale API to inspect nodes, approve subnet/exit routes, and manage keys. |
| **Ownscale** | [ownscale.net](https://ownscale.net/) · [GitHub](https://github.com/gabriel-vasile/ownscale) | Open-source multi-tenant coordination server and web console built on Headscale for hosting multiple isolated organizations (tailnets) on one server (`BSD-3-Clause`, early `v0.1.x`). |

## Agent Skills (`skills/`)

Reusable, sanitized skills for AI agents (symlink or copy `skills/*` into `~/.agents/skills/`, `~/.config/opencode/skills/`, or `~/.hermes/skills/`):

| Skill | Scope |
|---|---|
| [skills/headscale-deploy](skills/headscale-deploy/SKILL.md) | New rollout from Phase 0 intake and 3-node pilot to multi-site production |
| [skills/headscale-ops](skills/headscale-ops/SKILL.md) | Hub validation (`0.29.9`), upgrades, DERP/Headplane ops, `unattended-upgrades`, `subnet-router` migration, [headscale-audit.sh](skills/headscale-ops/scripts/headscale-audit.sh), and [headscale-node-probe.py](skills/headscale-ops/scripts/headscale-node-probe.py) |
| [skills/tailscale-ops](skills/tailscale-ops/SKILL.md) | Node CLI triage, 4-layer isolation, `serve`/`funnel`, and [tailscale-health.sh](skills/tailscale-ops/scripts/tailscale-health.sh) |

## Examples (`examples/`)

Ready-to-use templates in [examples/](examples/README.md): `pilot-caddy/`, `hub-traefik-headplane/`, `edge-vps/`, `backups/` (`age` + Litestream), `systemd/` (`tailscale-ethtool.service`, `tailnet-canary.sh`), `e2e-upgrade-test/`, `gitops-acl/`, `provisioning/` (`cloud-init`, client `ansible-tailscale.yml`, and hub `ansible-headscale-hub.yml`), `k8s-sidecar/`, and `observability/`.

- **Automation Scope:** The repository ships provider-agnostic templates (Docker Compose, Caddy/Traefik, `systemd`, `cloud-init`, and Ansible for both the hub and clients on Ubuntu/Debian). Cloud-specific Terraform modules (AWS/GCP/Hetzner) are intentionally out of scope to avoid provider lock-in; teams wanting declarative Headscale resource management can pair this guide with the community `headscale` Terraform provider (see [ADVANCED.md](ADVANCED.md)).

## Repository Structure

```text
tailscale-self-hosted-guide/
├── LICENSE            # MIT License
├── README.md          # English (primary)
├── README_RU.md       # Russian
├── QUICKSTART.md      # 3-node baseline rollout plan (EN)
├── Headscale.md       # Full deployment & operations guide (EN)
├── AGENTS.md          # AI-agent automation runbook (EN)
├── ADVANCED.md        # Track 3: DevOps, K8s, observability & scale (EN)
├── ALTERNATIVES.md    # Comparison with open-source alternatives (EN)
├── CASE_STUDIES.md    # Production case studies & scenarios (EN)
├── GLOSSARY.md        # Repo-wide networking & Zero-Trust glossary (EN)
├── CHANGELOG.md       # Changelog (EN)
├── examples/          # Copy-ready compose, Caddy, backup, systemd & E2E templates
├── skills/            # Reusable AI-agent skills (EN)
├── scripts/           # Repository validation scripts
├── tests/             # Unit tests for operational scripts
└── ru/
    ├── QUICKSTART.md  # 3-node baseline rollout plan (RU)
    ├── Headscale.md   # Full deployment & operations guide (RU)
    ├── AGENTS.md      # AI-agent automation runbook (RU)
    ├── ADVANCED.md    # Track 3: DevOps, K8s, observability & scale (RU)
    ├── ALTERNATIVES.md # Comparison with open-source alternatives (RU)
    ├── CASE_STUDIES.md # Production case studies & scenarios (RU)
    ├── GLOSSARY.md    # Repo-wide networking & Zero-Trust glossary (RU)
    ├── CHANGELOG.md   # Changelog (RU)
    └── skills/        # Reusable AI-agent skills (RU)
```

## Target Versions

- **Headscale:** `0.29.x` (verified on `0.29.9`; `0.30.x` migration notes included)
- **Tailscale clients:** `stable` (`≥ 1.104.4`; protocol floor `v1.80.0` on Headscale `0.29.6+`)
- **Reverse proxy:** `Caddy` or `Traefik`
- **Optional:** `Headplane 0.8.3`, `AdGuard Home v0.107.79`

## Roadmap & Backlog

- **`v2.0.0` (Backlog — Stable `Headscale 0.30.x` Track):** once `0.30.x` and compatible `Headplane` ship as stable releases, freeze `0.29.x` as an `v1.x` LTS tag and migrate `main` to `0.30.x` (`check all`, `debug health`, `/api/v2`, OAuth clients, Kubernetes Operator compatibility, and E2E-verified upgrade path).

> All domains, IP addresses, and subnets in examples (`example.com`, `203.0.113.10`, `10.42.0.0/24`) are placeholders. Replace them with your own values and validate on pilot nodes before production rollout.
