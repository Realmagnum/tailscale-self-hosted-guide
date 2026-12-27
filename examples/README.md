# Examples & Starter Templates

Copy-ready configurations and operational scripts referenced by [Headscale.md](../Headscale.md) and [QUICKSTART.md](../QUICKSTART.md).

> Replace all placeholder domains (`example.com`), public IPs (`203.0.113.10`), subnets (`10.42.0.0/24`), and secrets before deploying.

| Directory | Purpose |
|---|---|
| [pilot-caddy/](pilot-caddy/) | 3-node quickstart hub (`Headscale 0.29.9` + Host Caddy + pinned bridge subnet) |
| [hub-traefik-headplane/](hub-traefik-headplane/) | Production hub (`Headscale 0.29.9` + `Headplane 0.8.3` + Traefik + `derp.yaml`) |
| [edge-vps/](edge-vps/) | Public Edge VPS Caddyfile with security headers and `@tailnetOnly` path guard |
| [backups/](backups/) | Encrypted `age` + `sqlite3 .backup` script and `litestream.yml` S3 WAL config |
| [systemd/](systemd/) | Persistent `ethtool` UDP GRO unit and `tailnet-canary.sh` data-plane monitor |
| [e2e-upgrade-test/](e2e-upgrade-test/) | Disposable Docker Compose rehearsal for `0.29.9 -> 0.30.x` upgrades |
