# CHANGELOG

🌐 **English** · [Русская версия](ru/CHANGELOG.md)

## v1.7.1 (2026-12-29) — Re-Audit Regression Fixes, SHA-Pinned CI & Glossary Enrichment

- **Ansible & `cloud-init`:** prevented default `PermitRootLogin no` lockout in `ansible-headscale-hub.yml`, renamed SSH drop-in to `00-headscale-hardening.conf` (`first-match-wins`), added `sshd -t`, full UFW cleanup, disposable-container `configtest`, and `Restart headscale` handler; added empty-key guards and `trap` cleanup to `ansible-tailscale.yml` and `cloud-init-tailscale.yaml`.
- **K8s, Compose & Scripts:** split per-container `emptyDir` volumes + `TS_SOCKET`/`TS_STATE_DIR` in `examples/k8s-sidecar/deployment.yaml`; fixed Headplane distroless healthcheck (`/bin/hp_healthcheck`), added IPv6 `fd7a:115c:a1e0::/48` to Traefik `ipAllowList`, and bound `metrics_listen_addr` to `127.0.0.1:9090`; added same-FS staging `mv`, flow-YAML/legacy-`acls` support in `headscale-audit.sh`, and HTTP redirect blocking in `headscale-node-probe.py`.
- **CI, Docs & Glossary:** pinned all GitHub Actions by commit SHA, added `caddy validate` + K8s/Prometheus YAML checks in CI, synced `Headscale.md` and `CASE_STUDIES.md`, and enriched [GLOSSARY.md](GLOSSARY.md) / [ru/GLOSSARY.md](ru/GLOSSARY.md) with 13 DevSecOps terms.

## v1.7.0 (2026-12-29) — DevSecOps Hardening Pass (P0 + P1)

- **Perimeter, K8s & CI/CD:** fixed `@tailnetOnly` path bypass (`path_regexp (?i)^/(admin|webhook)(/|$)` + IPv6 tailnet) in `examples/edge-vps/Caddyfile`; scoped K8s RBAC to `resourceNames` + disabled Pod `automountServiceAccountToken` + Restricted PSS in `examples/k8s-sidecar/deployment.yaml`; fixed expression injection and added least-privilege `permissions` across `.github/workflows/*.yml`.
- **Containers, Proxy & ACLs:** added `no-new-privileges`, `cap_drop: [ALL]`, `read_only: true`, `pids_limit`, and `:ro` config mounts to Compose templates; added Traefik `ipAllowList` + internal network in `hub-traefik-headplane/`; narrowed `trusted_proxies` to `/32` and `tag:edge` to `tag:app-n8n`.
- **Provisioning, Backups & Monitoring:** switched `ansible-headscale-hub.yml` starter ACL to `{"grants": []}`, added `sshd` hardening + UFW open-rule cleanup + `0700` `data`/`run`; switched `ansible-tailscale.yml` and `cloud-init` to `--authkey=file:/run/tailscale-authkey`; added `umask 077` + atomic `mv` to `headscale-backup.sh`; added Litestream S3 SSE-KMS/IAM warnings, `systemd` sandboxing, `https://` validation in `headscale-node-probe.py`, structural YAML/JSON parsing in `headscale-audit.sh`, and synced AI-agent guardrails across `skills/*/SKILL.md`.

## v1.6.3 (2026-12-29) — OpenSSH Post-Quantum Crypto-Agility & Agent SSH Guardrails

- Added OpenSSH hardening and post-quantum crypto-agility guide (`P0`–`P3` profiles, hybrid PQ KEX, ECDSA P-384 / `ssh-mldsa44-ed25519` / `ssh-mldsa87-p384` upstream status, CC BY 4.0 attribution) in [ADVANCED.md](ADVANCED.md#34-openssh-hardening--post-quantum-crypto-agility) and [ru/ADVANCED.md](ru/ADVANCED.md#34-харденинг-openssh-и-постквантовая-крипто-агильность), plus concise Track 2 updates in [Headscale.md](Headscale.md) and [ru/Headscale.md](ru/Headscale.md).
- Added AI-agent SSH & trust-boundary guardrails in [AGENTS.md](AGENTS.md) and [ru/AGENTS.md](ru/AGENTS.md).
- Added Hybrid PQ KEX, Hybrid PQ Signatures, and Crypto-Agility / HNDL entries to [GLOSSARY.md](GLOSSARY.md) and [ru/GLOSSARY.md](ru/GLOSSARY.md).
- Added `headscale_ssh_allowed_cidrs` management-network SSH restriction to [examples/provisioning/ansible-headscale-hub.yml](examples/provisioning/ansible-headscale-hub.yml).

## v1.6.2 (2026-12-29) — Hub Ansible Playbook, `ansible-lint` CI & Automation Scope

- Added provider-agnostic hub provisioning playbook [examples/provisioning/ansible-headscale-hub.yml](examples/provisioning/ansible-headscale-hub.yml) (Docker Engine, Host Caddy, UFW, `fail2ban`, `systemd-journald` cap, `unattended-upgrades`, Headscale `0.29.9` `configtest`, and scheduled `age` backups).
- Added `ansible-lint` validation for all provisioning playbooks in `.github/workflows/validate.yml`.
- Updated `README.md`, `README_RU.md`, `ADVANCED.md`, `ru/ADVANCED.md`, and `examples/README.md` with the full `examples/` inventory and an explicit **Automation Scope** note.

## v1.6.1 (2026-12-29) — Track 2 / Track 3 Rebalance

- Rebalanced [Headscale.md](Headscale.md) (`ru/Headscale.md`) vs. [ADVANCED.md](ADVANCED.md) (`ru/ADVANCED.md`) while keeping Tracks 1 and 2 fully self-contained:
  - Moved Edge VPS ingress, high-throughput/non-SNAT site-to-site `subnet-router` tuning, Litestream S3 replication, SPOF removal + standalone `derper` (`derp.yaml`), scaling limits, multi-tenancy/Ownscale, and the `0.30.x` upgrade guide into `ADVANCED.md` / `ru/ADVANCED.md`, replacing them with crisp cross-links in `Headscale.md` / `ru/Headscale.md`.

## v1.6.0 (2026-12-29) — Detailed Solution Profiles & Repo-Wide Glossary

- Expanded [ALTERNATIVES.md](ALTERNATIVES.md) and [ru/ALTERNATIVES.md](ru/ALTERNATIVES.md) with detailed profiles (positioning, key features, pros, cons & limits) for 7 flagship self-hosted solutions (`Tailscale + Headscale`, `NetBird`, `Nebula`, `ZeroTier`, `OpenZiti`, `Yggdrasil`, `EasyTier`).
- Added repo-wide bilingual [GLOSSARY.md](GLOSSARY.md) and [ru/GLOSSARY.md](ru/GLOSSARY.md) covering 50+ networking, NAT-traversal, Zero-Trust, Linux, and operations terms across all tracks.
- Wired into `README.md`, `README_RU.md`, `Headscale.md`, `ru/Headscale.md`, `mkdocs.yml`, and `scripts/validate_repo.py`.

## v1.5.0 (2026-12-29) — Open-Source Alternatives Comparison & Case Studies

- Added [ALTERNATIVES.md](ALTERNATIVES.md) and [ru/ALTERNATIVES.md](ru/ALTERNATIVES.md):
  - Concise comparison matrix of **Tailscale + Headscale** against 9 open-source/self-hosted alternatives (`NetBird`, `Nebula`, `Netmaker`, `ZeroTier`, `OpenZiti`, `Yggdrasil` / `yggdrasil-go`, `EasyTier`, `tinc`, and raw WireGuard) for both homelab and corporate production.
  - Architectural breakdown of coordinated mesh vs. serverless P2P (`Yggdrasil`, `EasyTier`, `tinc`) and a dedicated section of real-world deployment case studies with canonical source links.
- Wired into `README.md`, `README_RU.md`, `Headscale.md`, `ru/Headscale.md`, `mkdocs.yml`, and `scripts/validate_repo.py`.

## v1.4.0 (2026-12-27) — Advanced Track (`ADVANCED.md`), Live `policy check` CI & MkDocs Pages

- **Track 3 (`ADVANCED.md`, `ru/ADVANCED.md`):** added the dedicated advanced track covering GitOps `acl.hujson` `"tests"`, `cloud-init`/`Ansible`/`Terraform` provisioning, Kubernetes `containerboot` sidecars/`subnet-router`, Go `tsnet`, selective egress without `0.0.0.0/0`, verified `0.29.9` Prometheus metrics/alerts, audit/JIT/compliance boundaries, `NETMAP` for overlapping LANs, Active-Standby HA, and 500–1,000+ node sharding—while keeping `QUICKSTART.md` and `Headscale.md` fully self-contained.
- **Verified `examples/`:** added `examples/gitops-acl/`, `examples/provisioning/`, `examples/k8s-sidecar/`, and `examples/observability/`.
- **Strengthened CI & Docs Site:** added live `headscale:0.29.9 policy check` (including `"tests"` evaluation) in `.github/workflows/validate.yml`, version-pin & shared-script checks in `scripts/validate_repo.py`, scheduled E2E rehearsal (`.github/workflows/e2e-rehearsal.yml`), MkDocs Material site (`mkdocs.yml` + `.github/workflows/docs.yml`), and logged `v2.0.0` (`0.30.x`) in the README backlog.

## v1.3.1 (2026-12-27) — Production Case Studies & Reusable Scenarios

- Added [CASE_STUDIES.md](CASE_STUDIES.md) and [ru/CASE_STUDIES.md](ru/CASE_STUDIES.md):
  - Six real-world production case studies (Berry AI 1,000+ Headscale nodes, Instacart multi-cloud, Dexory `4via6` robots, Finter 4G/CGNAT IoT, Mercari managed GCP exit nodes, and 100–200+ ephemeral CI/CD runners / `tsnet` / Kubernetes Operator) with a Headscale `0.29.x` vs. Tailscale SaaS transferability matrix.
  - Four copy-ready `Headscale 0.29.x` operational scenarios (Managed Egress & IP Allowlist, Ephemeral CI/CD Deployments, 4G/CGNAT IoT + Ansible Hub-and-Spoke, and Multi-Cloud Bridging).
- Added the **Applicability & Scaling in Production** overview at the top of [README.md](README.md) and [README_RU.md](README_RU.md), linked from `Headscale.md`, and enforced EN/RU parity in `scripts/validate_repo.py`.

## v1.3.0 (2026-12-27) — Technical Fixes, `examples/`, Operational Scripts, OIDC/Client Guides & CI

- **Technical fixes:**
  - Fixed `trusted_proxies` for Docker bridge + Host Caddy (`172.28.0.0/24` pinned subnet + `healthcheck` in `QUICKSTART.md`, `Headscale.md`, and `examples/pilot-caddy/`).
  - Fixed `unattended-upgrades` `Origins-Pattern` to use AND syntax (`"origin=Tailscale,site=pkgs.tailscale.com";`).
  - Added `PRAGMA integrity_check` to `headscale-backup.sh` and an explicit 5-step DR restore procedure warning to remove stale `db.sqlite-wal` and `db.sqlite-shm`.
  - Documented the Edge VPS `not remote_ip 100.64.0.0/10` public-DNS trap for `/admin/*` paths.
  - Upgraded `headscale-node-probe.py` (EN/RU) to merge `forced_tags` + `valid_tags` + `tags`, support `PROBE_TAGS`, `WEBHOOK_TOKEN`, `WEBHOOK_FORMAT=json|text`, and fail with exit code `2` when 0 nodes match (`ALLOW_EMPTY=1` to override).
- **New content & templates:**
  - Added Windows, macOS, iOS/Android onboarding, `--ephemeral` preauth keys, minimal `0.29.9` `oidc:` config block, IPv6/NAT64 warning, Headplane `compose.yaml` + Host Caddy `/admin*` block, and Quick Navigation table in `Headscale.md` / `ru/Headscale.md`.
  - Added `examples/` (`pilot-caddy/`, `hub-traefik-headplane/`, `edge-vps/`, `backups/`, `systemd/`, `e2e-upgrade-test/`), `headscale-audit.sh` (EN/RU), and unit tests in `tests/`.
- **Repo hygiene & CI:** added `LICENSE` (MIT), `.gitattributes` (LF), `scripts/validate_repo.py`, GitHub Actions CI (`.github/workflows/validate.yml` with `shellcheck`, unit tests, and real `headscale/headscale:0.29.9 configtest` + `policy check`), and full EN/RU parity in `README_RU.md`.

## v1.2.2 (2026-12-27) — Edge VPS Public Ingress, Litestream S3 DR, VPS Hardening & E2E Upgrade Rehearsal

- **Edge VPS public ingress (`Headscale.md`, `ru/Headscale.md`):** documented publishing selected services behind CGNAT/NAT via a public Edge VPS (`tag:edge`), least-privilege `grants` (`tag:edge → tag:srv` app ports only, no SSH), Caddy security headers + `not remote_ip 100.64.0.0/10` path guard (`/admin/*`, `/webhook/*`), and mandatory `--accept-dns=false` when co-located on the hub.
- **VPS baseline hardening:** added `authorized_keys` guard before disabling SSH passwords, `fail2ban` incremental bans (`bantime.increment = true`), `systemd-journald` disk cap (`SystemMaxUse=500M`, `MaxRetentionSec=1month`), and `ufw allow in on tailscale0`.
- **Litestream S3 DR & E2E upgrade rehearsal (`Headscale.md`, `ru/Headscale.md`, `headscale-ops` EN/RU):** added continuous SQLite WAL replication to S3 via Litestream (with separate `age`/secrets backup for `config/` and private keys) and Docker Compose E2E upgrade rehearsal before `0.29.9 → 0.30.x`.

## v1.2.1 (2026-12-26) — Multi-Tenancy/Ownscale, Ecosystem Links & Linux/LXC Subnet-Router Guide

- Added multi-tenancy overview (`Users` / legacy `Namespaces` vs. separate Headscale instances vs. [Ownscale](https://ownscale.net/)) in `Headscale.md`, `ru/Headscale.md`, `AGENTS.md`, and `ru/AGENTS.md`.
- Added **Ecosystem & Projects** table (Tailscale, Headscale, Headplane, Ownscale links and roles) to `README.md` and `README_RU.md`.
- Added step-by-step Debian/Ubuntu Tailscale client installation (`pkgs.tailscale.com` + `install.sh`) and Linux/Proxmox LXC/Docker `subnet-router` isolation & troubleshooting (`FORWARD DROP`, `ufw`/`firewalld`, `TS_DEBUG_FIREWALL_MODE`, `/dev/net/tun` per `KB1130`, `--accept-routes=false` inside advertised LAN, `ts-forward`/`ts-input`, `ip_forward=0` in LXC) across `Headscale.md`, `QUICKSTART.md`, and `tailscale-ops` (EN & RU).

## v1.2.0 (2026-12-26) — Bilingual AI Agent Skills & Operational Hardening

- Added three sanitized, reusable AI-agent skills in both English (`skills/`) and Russian (`ru/skills/`): `headscale-deploy`, `headscale-ops` (with `unattended-upgrades-tailscale.md`, `subnet-router-migration.md`, and `scripts/headscale-node-probe.py`), and `tailscale-ops` (with `scripts/tailscale-health.sh`).
- Enriched `Headscale.md`, `ru/Headscale.md`, and skills with operational hardening: encrypted `age` backup script with 14-day retention (`sqlite3 .backup` + `config/` + private keys), `v1.80.0` client minimum enforced by `Headscale 0.29.6+`, Tailscale SaaS migration (`tailscale logout` + `--reset`), OIDC groups `v0.33` caveat, `database is locked` troubleshooting, and zero-Prometheus `headscale-node-probe.py` liveness probe.
- Updated `README.md`, `README_RU.md`, `AGENTS.md`, and `ru/AGENTS.md` with skill references and installation paths.

## v1.1.0 (2026-12-26) — Bilingual EN/RU Structure, `AGENTS.md`, `QUICKSTART.md` & Production Practices

- Converted repository to a symmetric bilingual layout: English as primary in root (`README.md`, `QUICKSTART.md`, `Headscale.md`, `AGENTS.md`, `CHANGELOG.md`) and Russian in `README_RU.md` + `ru/*`.
- Added `AGENTS.md` (`ru/AGENTS.md`) — AI-agent rollout runbook with Phase 0 intake questionnaire, plan format, phased gates, and rollback protocol.
- Added `QUICKSTART.md` (`ru/QUICKSTART.md`) — concise 3-node baseline rollout plan (1 hub VPS + 1 endpoint + 1 office subnet router).
- Enriched `Headscale.md` (`ru/Headscale.md`) with field-tested production practices: Linux `subnet-router` UDP GRO forwarding (`ethtool` + `systemd`), PMTUD / TCP MSS clamping, asymmetric routing / `rp_filter=2` without SNAT, standalone multi-region `derper` (`derp.yaml`, `900–999`, `-verify-client-url-fail-open`), bootstrapping paradox avoidance, and Headscale CPU/netmap scaling limits.

## v1.0.0 (2026-12-26) — Unified Rewritten Guide (`Headscale 0.29.x` + `Headplane 0.8.x`)

- Merged `Headscale.md` (v1) and `Headscale-v2.md` into a single consistent guide; removed deprecated `Headscale-v2.md` and `Headscale.pdf` from root.
- Resolved hub topology contradiction (split vs. all-in-one with `--accept-dns=false`), enforced three-domain rule (`hs.`, `ts.`, `intra.`), provided complete `0.29.9` `config.yaml`, switched policies to `grants`, updated Headplane to `0.8.3`, added `0.30.x` migration notes (`v0.30.0-beta.1`), and verified configs/commands on `headscale/headscale:0.29.9`.
