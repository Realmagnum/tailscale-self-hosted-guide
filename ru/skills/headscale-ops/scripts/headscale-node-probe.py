#!/usr/bin/env python3
"""Лёгкая проба живости тегированных узлов Headscale без Prometheus.

Читает `headscale nodes list --output json` и сигнализирует, если узел с тегом из
PROBE_TAGS не выходил на связь дольше STALE_MINUTES минут. Подходит для запуска по
cron/systemd timer.

Переменные окружения:
  HS_CMD          Префикс команды вызова headscale CLI
  PROBE_TAGS      Список тегов через запятую (по умолчанию PROBE_TAG или "tag:srv")
  STALE_MINUTES   Порог устаревания в минутах (по умолчанию 15)
  ALLOW_EMPTY     "1" разрешает 0 совпавших узлов без возврата кода 2
  WEBHOOK_URL     Необязательный HTTP(S)-адрес для алертов
  WEBHOOK_TOKEN   Необязательный Bearer-токен для заголовка Authorization
  WEBHOOK_FORMAT  "text" (по умолчанию, для ntfy) или "json" (Slack/Discord/webhooks)

Внимание: в Headscale 0.30.x меняются имена полей `-o json` (например, `given_name` -> `name`,
`online` -> `connectedToControl`, `forced_tags`/`valid_tags` -> `tags`). После обновления
до 0.30.x перепроверьте вывод CLI.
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
        print(f"ОШИБКА: не удалось получить список узлов Headscale: {exc}", file=sys.stderr)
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
            seen_str = last_seen.isoformat() if last_seen else "никогда"
            online_note = ", online=False" if online_state is False else ""
            stale.append(f"{name} (last_seen: {seen_str}{online_note})")

    tags_label = ",".join(sorted(cfg["probe_tags"]))
    if checked == 0 and not cfg["allow_empty"]:
        msg = (
            f"ОШИБКА: не найдено ни одного узла с тегом {tags_label}. "
            "Проверьте PROBE_TAGS или имена полей JSON после обновления Headscale."
        )
        print(msg, file=sys.stderr)
        return 2

    if stale:
        msg = f"Headscale: устаревшие узлы {tags_label} (>{cfg['stale_minutes']} мин): " + ", ".join(stale)
        print(msg, file=sys.stderr)
        try:
            send_alert(
                msg,
                cfg["webhook_url"],
                cfg["webhook_token"],
                cfg["webhook_format"],
            )
        except Exception as exc:
            print(f"ПРЕДУПРЕЖДЕНИЕ: не удалось отправить webhook: {exc}", file=sys.stderr)
        return 1

    print(f"OK: проверено узлов {tags_label}: {checked}, все в пределах {cfg['stale_minutes']} мин")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
