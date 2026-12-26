#!/usr/bin/env bash
# One-shot tailnet health snapshot. Read-only.
set -u
TS="${TS:-tailscale}"

section() { printf '\n=== %s ===\n' "$1"; }

section version
"$TS" version 2>&1 | head -3

section status
"$TS" status 2>&1 | head -40

section json-summary
"$TS" status --json 2>/dev/null | python3 -c '
import json,sys
d=json.load(sys.stdin)
print("BackendState:", d.get("BackendState"))
print("Self:", d.get("Self",{}).get("HostName"), d.get("Self",{}).get("TailscaleIPs"))
print("Tailnet:", d.get("CurrentTailnet",{}).get("Name"), d.get("MagicDNSSuffix"))
health=d.get("Health") or []
print("Health:", health if health else "ok")
peers=d.get("Peer") or {}
online=sum(1 for p in peers.values() if p.get("Online"))
print("Peers: %d total, %d online" % (len(peers), online))
for p in peers.values():
    if not p.get("Online"):
        print("  offline:", p.get("HostName"), p.get("TailscaleIPs",["?"])[0])
' 2>&1 || echo "(json parse failed - is tailscaled running?)"

section netcheck
"$TS" netcheck 2>&1 | sed -n '1,25p'

section exit-nodes
"$TS" exit-node list 2>&1 | head -15

section serve
"$TS" serve status 2>&1 | head -20
