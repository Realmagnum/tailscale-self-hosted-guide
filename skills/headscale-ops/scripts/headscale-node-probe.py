#!/usr/bin/env python3
"""Lightweight Headscale control-plane liveness probe for tagged nodes.

Checks `headscale nodes list --output json` and alerts if any node with PROBE_TAG
has not been seen within STALE_MINUTES. Designed for cron/systemd timers when
Prometheus is not deployed.

Note: Headscale 0.30.x renames several `-o json` fields (e.g., `given_name` -> `name`,
`online` -> `connectedToControl`). Re-verify JSON keys after upgrading to 0.30.x.
"""

import json
import os
import shlex
import subprocess
import sys
import urllib.request
from datetime import datetime, timedelta, timezone


HS_CMD = shlex.split(
    os.environ.get(
        "HS_CMD",
        "docker compose -f /opt/headscale/compose.yaml exec -T headscale headscale",
    )
)
PROBE_TAG = os.environ.get("PROBE_TAG", "tag:srv")
STALE_MINUTES = int(os.environ.get("STALE_MINUTES", "15"))
WEBHOOK_URL = os.environ.get("WEBHOOK_URL", "").strip()


def list_nodes() -> list[dict]:
    proc = subprocess.run(
        [*HS_CMD, "nodes", "list", "--output", "json"],
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(proc.stdout or "[]")


def parse_last_seen(node: dict) -> datetime | None:
    val = node.get("last_seen") or node.get("lastSeen")
    if isinstance(val, dict) and "seconds" in val:
        return datetime.fromtimestamp(int(val["seconds"]), timezone.utc)
    if isinstance(val, str) and val:
        return datetime.fromisoformat(val.replace("Z", "+00:00"))
    return None


def node_tags(node: dict) -> list[str]:
    return (
        node.get("forced_tags")
        or node.get("forcedTags")
        or node.get("valid_tags")
        or node.get("validTags")
        or []
    )


def send_alert(message: str) -> None:
    if not WEBHOOK_URL:
        return
    req = urllib.request.Request(
        WEBHOOK_URL,
        data=message.encode("utf-8"),
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=10):
        pass


def main() -> int:
    try:
        nodes = list_nodes()
    except Exception as exc:
        print(f"ERROR: failed to query headscale nodes: {exc}", file=sys.stderr)
        return 2

    now = datetime.now(timezone.utc)
    threshold = timedelta(minutes=STALE_MINUTES)
    stale: list[str] = []
    checked = 0

    for node in nodes:
        if PROBE_TAG not in node_tags(node):
            continue
        checked += 1
        last_seen = parse_last_seen(node)
        if last_seen is None or (now - last_seen) > threshold:
            name = node.get("given_name") or node.get("name") or str(node.get("id", "unknown"))
            seen_str = last_seen.isoformat() if last_seen else "never"
            stale.append(f"{name} (last_seen: {seen_str})")

    if stale:
        msg = f"Headscale stale {PROBE_TAG} nodes (>{STALE_MINUTES}m): " + ", ".join(stale)
        print(msg, file=sys.stderr)
        try:
            send_alert(msg)
        except Exception as exc:
            print(f"WARN: webhook delivery failed: {exc}", file=sys.stderr)
        return 1

    print(f"OK: {checked} {PROBE_TAG} node(s) seen within {STALE_MINUTES}m")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
