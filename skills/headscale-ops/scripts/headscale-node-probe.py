#!/usr/bin/env python3
"""Lightweight Headscale control-plane liveness probe for tagged nodes.

Checks `headscale nodes list --output json` and alerts if any node matching
PROBE_TAGS has not been seen within STALE_MINUTES. Designed for cron/systemd
timers when Prometheus is not deployed.

Environment variables:
  HS_CMD          Command prefix to invoke headscale CLI
  PROBE_TAGS      Comma-separated tags to probe (default: PROBE_TAG or "tag:srv")
  STALE_MINUTES   Threshold in minutes before a node is considered stale (default: 15)
  ALLOW_EMPTY     Set to "1" to allow zero matched nodes without returning exit code 2
  WEBHOOK_URL     Optional HTTPS endpoint for alerts
  WEBHOOK_TOKEN   Optional Bearer token for Authorization header
  WEBHOOK_FORMAT  "text" (default, for ntfy/plain) or "json" (for Slack/Discord/webhooks)

Note: Headscale 0.30.x renames several `-o json` fields (e.g., `given_name` -> `name`,
`online` -> `connectedToControl`, `forced_tags`/`valid_tags` -> `tags`). Re-verify JSON
keys after upgrading to 0.30.x.
"""

from __future__ import annotations

import json
import os
import shlex
import subprocess
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone


def get_config() -> dict:
    raw_tags = os.environ.get("PROBE_TAGS") or os.environ.get("PROBE_TAG", "tag:srv")
    tags = {t.strip() for t in raw_tags.split(",") if t.strip()}
    return {
        "hs_cmd": shlex.split(
            os.environ.get(
                "HS_CMD",
                "docker compose -f /opt/headscale/compose.yaml exec -T headscale headscale",
            )
        ),
        "probe_tags": tags or {"tag:srv"},
        "stale_minutes": int(os.environ.get("STALE_MINUTES", "15")),
        "allow_empty": os.environ.get("ALLOW_EMPTY", "0") == "1",
        "webhook_url": os.environ.get("WEBHOOK_URL", "").strip(),
        "webhook_token": os.environ.get("WEBHOOK_TOKEN", "").strip(),
        "webhook_format": os.environ.get("WEBHOOK_FORMAT", "text").strip().lower(),
    }


def list_nodes(hs_cmd: list[str]) -> list[dict]:
    proc = subprocess.run(
        [*hs_cmd, "nodes", "list", "--output", "json"],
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


def node_tags(node: dict) -> set[str]:
    merged: set[str] = set()
    for key in ("forced_tags", "forcedTags", "valid_tags", "validTags", "tags"):
        val = node.get(key)
        if isinstance(val, list):
            merged.update(str(item) for item in val if item)
    return merged


def is_online(node: dict) -> bool | None:
    if "online" in node:
        return bool(node["online"])
    if "connectedToControl" in node:
        return bool(node["connectedToControl"])
    return None


class NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError(f"HTTP redirects are not allowed for WEBHOOK_URL: {newurl}")


def send_alert(
    message: str,
    webhook_url: str,
    webhook_token: str = "",
    webhook_format: str = "text",
) -> None:
    if not webhook_url:
        return
    if urllib.parse.urlparse(webhook_url).scheme != "https":
        raise ValueError("WEBHOOK_URL must use https://")
    headers: dict[str, str] = {}
    if webhook_token:
        headers["Authorization"] = f"Bearer {webhook_token}"
    if webhook_format == "json":
        payload = json.dumps({"text": message, "content": message}).encode("utf-8")
        headers["Content-Type"] = "application/json"
    else:
        payload = message.encode("utf-8")
    req = urllib.request.Request(webhook_url, data=payload, headers=headers, method="POST")
    opener = urllib.request.build_opener(NoRedirectHandler())
    with opener.open(req, timeout=10):
        pass


def main() -> int:
    cfg = get_config()
    try:
        nodes = list_nodes(cfg["hs_cmd"])
    except Exception as exc:
        print(f"ERROR: failed to query headscale nodes: {exc}", file=sys.stderr)
        return 2

    now = datetime.now(timezone.utc)
    threshold = timedelta(minutes=cfg["stale_minutes"])
    stale: list[str] = []
    checked = 0

    for node in nodes:
        if not (cfg["probe_tags"] & node_tags(node)):
            continue
        checked += 1
        last_seen = parse_last_seen(node)
        online_state = is_online(node)
        if last_seen is None or (now - last_seen) > threshold:
            name = node.get("given_name") or node.get("name") or str(node.get("id", "unknown"))
            seen_str = last_seen.isoformat() if last_seen else "never"
            online_note = ", online=False" if online_state is False else ""
            stale.append(f"{name} (last_seen: {seen_str}{online_note})")

    tags_label = ",".join(sorted(cfg["probe_tags"]))
    if checked == 0 and not cfg["allow_empty"]:
        msg = (
            f"ERROR: 0 nodes matched {tags_label}. "
            "Check PROBE_TAGS or JSON field names after Headscale upgrade."
        )
        print(msg, file=sys.stderr)
        return 2

    if stale:
        msg = f"Headscale stale {tags_label} nodes (>{cfg['stale_minutes']}m): " + ", ".join(stale)
        print(msg, file=sys.stderr)
        try:
            send_alert(
                msg,
                cfg["webhook_url"],
                cfg["webhook_token"],
                cfg["webhook_format"],
            )
        except Exception as exc:
            print(f"WARN: webhook delivery failed: {exc}", file=sys.stderr)
        return 1

    print(f"OK: {checked} {tags_label} node(s) seen within {cfg['stale_minutes']}m")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
