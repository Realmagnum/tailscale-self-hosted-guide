---
name: tailscale-ops
description: "Operate and troubleshoot a Tailscale tailnet via local CLI: status, 4-layer path triage, serve/funnel, exit nodes, and DNS/firewall traps."
---

# Tailscale Ops & Troubleshooting Skill

🌐 **English** · [Русская версия](../../ru/skills/tailscale-ops/SKILL.md)

Use this skill to inspect tailnet health, isolate connectivity failures, or manage `exit-node`, `serve`, and `funnel` on a node.

## 1. Read-Only Baseline

Run `scripts/tailscale-health.sh` (or `tailscale status` + `tailscale netcheck`) before making any changes.

```bash
tailscale status
tailscale netcheck
tailscale ping <node>
tailscale nc -vz <ip> <port>
```

Use `tailscale status --json` with `python3 -c 'import json,sys; ...'` rather than scraping the table.

## 2. 4-Layer Isolation Procedure

1. **`tailscale ping <ip>` (disco):** proves WireGuard/DERP path and node key.
2. **`tailscale ping --icmp <ip>`:** proves end-to-end ICMP to the OS and return route in the peer's `netmap`.
3. **`ping -4 <ip>` vs. `ping -6 <fd7a:...>`:** separates IPv6 path issues from IPv4.
4. **`tailscale nc -vz <ip> <port>` / `curl -v`:** tests the actual TCP port and host firewall.

Quick path recovery:
- `tailscale debug restun` — re-binds STUN/NAT after gateway changes.
- `tailscale debug force-prefer-derp 999` (reset `0`) — tests mixed-DERP routing without editing server config.

## 3. Common Pitfalls

- **`tailscale ping` pong ≠ TCP reachable:** tagged nodes (`tag:srv`) do not inherit user ACLs, and Windows Firewall blocks inbound on `-InterfaceAlias Tailscale` by default. Always verify with `tailscale nc -vz`.
- **`UDP: false` in `netcheck`:** the local client's network is broken, not the remote peers. Re-verify from a public-IP host before blaming peers.
- **Windows `ping <name>`:** Windows prefers `AAAA` (`fd7a:115c:a1e0::x`); if IPv6 is broken, `ping <name>` fails even when `ping -4 <ip>` works.
- **Docker Tailscale crash-loop:** changing `TS_EXTRA_ARGS` without `--reset` causes `requires mentioning all non-default flags`. Add `--reset` once or pass all non-default flags.
- **Split-DNS & `/etc/hosts` traps:** if a `subnet-router` goes down, split-DNS pointing at a LAN resolver hangs; a stale `/etc/hosts` fallback pointing at a dead IP produces identical timeouts.
- **`serve` vs. `funnel`:** `serve` is tailnet-only; `funnel` exposes to the public internet (use only on explicit request). Existing rules persist until `tailscale serve reset`.
- **Linux `subnet-router` stalls:** enable `ethtool -K <nic> rx-udp-gro-forwarding on rx-gro-list off` and TCP MSS clamping (`--clamp-mss-to-pmtu`).
- **Migrating from Tailscale SaaS:** an already-logged-in client silently ignores `--login-server`; run `sudo tailscale logout` first, then `sudo tailscale up --login-server=https://hs.example.com --reset`.
