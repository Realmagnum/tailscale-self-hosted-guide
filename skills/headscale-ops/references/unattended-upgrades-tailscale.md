# Auto-Updating Tailscale Clients via `unattended-upgrades`

🌐 **English** · [Русская версия](../../../ru/skills/headscale-ops/references/unattended-upgrades-tailscale.md)

## Why a Custom Origins Pattern Is Needed

The official Tailscale apt repo (`https://pkgs.tailscale.com/stable/<distro> <codename> main`) publishes a `Release` file with `Origin: Tailscale`, `Site: pkgs.tailscale.com`, and an **empty `Archive` field**. Standard distro patterns (`origin=Ubuntu,codename=noble`) never match an empty `Archive`.

## Configuration

Create `/etc/apt/apt.conf.d/51unattended-upgrades-tailscale` (`root:root`, `0644`) on every apt-based host (including LXC subnet routers):

```apt
Unattended-Upgrade::Origins-Pattern {
    "origin=Tailscale,site=pkgs.tailscale.com";
};
```

Separate lines in `Origins-Pattern` are ORed; comma-separated tokens on a single line are ANDed.

Ensure `unattended-upgrades` is installed and `/etc/apt/apt.conf.d/20auto-upgrades` enables periodic runs:

```apt
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
```

## Verification & Pitfalls

- Verify allowed origins:
  ```bash
  unattended-upgrade --dry-run --debug 2>&1 | grep -i 'allowed origins'
  ```
  Expected output includes `site=pkgs.tailscale.com, origin=Tailscale`.
- Inspect repo metadata with system Python (`/usr/bin/python3` where `python3-apt` lives):
  ```bash
  /usr/bin/python3 -c "import apt; c=apt.Cache(); [print(v.version, o.origin, o.site, repr(o.archive)) for v in c['tailscale'].versions for o in v.origins]"
  ```
- On Ubuntu, `needrestart` can hang remote apt runs — use `DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a`.
