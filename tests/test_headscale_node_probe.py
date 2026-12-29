#!/usr/bin/env python3
"""Unit tests for EN and RU headscale-node-probe.py scripts."""

from __future__ import annotations

import importlib.util
import json
import os
import pathlib
import unittest
from datetime import datetime, timedelta, timezone
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROBE_PATHS = [
    ROOT / "skills" / "headscale-ops" / "scripts" / "headscale-node-probe.py",
    ROOT / "ru" / "skills" / "headscale-ops" / "scripts" / "headscale-node-probe.py",
]


def load_module(path: pathlib.Path, idx: int):
    spec = importlib.util.spec_from_file_location(f"probe_{idx}", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestHeadscaleNodeProbe(unittest.TestCase):
    def test_node_tags_merges_all_fields(self) -> None:
        for idx, path in enumerate(PROBE_PATHS):
            mod = load_module(path, idx)
            node = {
                "forced_tags": ["tag:srv"],
                "valid_tags": ["tag:dns"],
                "tags": ["tag:router"],
            }
            self.assertEqual(mod.node_tags(node), {"tag:srv", "tag:dns", "tag:router"})

    def test_zero_matched_nodes_returns_2_unless_allow_empty(self) -> None:
        for idx, path in enumerate(PROBE_PATHS):
            mod = load_module(path, idx)
            with mock.patch.object(mod, "list_nodes", return_value=[]):
                with mock.patch.dict(os.environ, {"PROBE_TAGS": "tag:srv", "ALLOW_EMPTY": "0"}, clear=False):
                    self.assertEqual(mod.main(), 2)
                with mock.patch.dict(os.environ, {"PROBE_TAGS": "tag:srv", "ALLOW_EMPTY": "1"}, clear=False):
                    self.assertEqual(mod.main(), 0)

    def test_030_schema_fresh_and_multi_tag(self) -> None:
        now_iso = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
        nodes = [
            {"id": 1, "name": "app-01", "tags": ["tag:srv"], "lastSeen": now_iso, "connectedToControl": True},
            {"id": 2, "name": "gw-01", "tags": ["tag:router"], "lastSeen": now_iso, "connectedToControl": True},
        ]
        for idx, path in enumerate(PROBE_PATHS):
            mod = load_module(path, idx)
            with mock.patch.object(mod, "list_nodes", return_value=nodes):
                with mock.patch.dict(os.environ, {"PROBE_TAGS": "tag:srv,tag:router"}, clear=False):
                    self.assertEqual(mod.main(), 0)

    def test_stale_node_alerts_with_bearer_and_json(self) -> None:
        old_ts = int((datetime.now(timezone.utc) - timedelta(minutes=60)).timestamp())
        nodes = [
            {
                "id": 1,
                "given_name": "wiki-01",
                "forced_tags": ["tag:srv"],
                "last_seen": {"seconds": old_ts},
                "online": False,
            }
        ]
        for idx, path in enumerate(PROBE_PATHS):
            mod = load_module(path, idx)
            captured = {}

            def fake_urlopen(req, timeout=10):
                captured["url"] = req.full_url
                captured["headers"] = dict(req.header_items())
                captured["data"] = req.data
                cm = mock.MagicMock()
                cm.__enter__.return_value = cm
                return cm

            fake_opener = mock.MagicMock()
            fake_opener.open.side_effect = fake_urlopen
            with mock.patch.object(mod, "list_nodes", return_value=nodes):
                with mock.patch.object(mod.urllib.request, "build_opener", return_value=fake_opener):
                    with mock.patch.dict(
                        os.environ,
                        {
                            "PROBE_TAGS": "tag:srv",
                            "STALE_MINUTES": "15",
                            "WEBHOOK_URL": "https://ntfy.example.com/alerts",
                            "WEBHOOK_TOKEN": "secret-tok",
                            "WEBHOOK_FORMAT": "json",
                        },
                        clear=False,
                    ):
                        self.assertEqual(mod.main(), 1)

            self.assertEqual(captured["url"], "https://ntfy.example.com/alerts")
            self.assertEqual(captured["headers"].get("Authorization"), "Bearer secret-tok")
            body = json.loads(captured["data"].decode("utf-8"))
            self.assertIn("wiki-01", body["text"])
            self.assertIn("online=False", body["text"])

    def test_non_https_webhook_rejected(self) -> None:
        for idx, path in enumerate(PROBE_PATHS):
            mod = load_module(path, idx)
            for bad_url in ("http://ntfy.example.com/alerts", "file:///etc/passwd"):
                with self.assertRaises(ValueError):
                    mod.send_alert("test", bad_url)
            handler = mod.NoRedirectHandler()
            with self.assertRaises(ValueError):
                handler.redirect_request(None, None, 302, "Found", {}, "http://127.0.0.1/")


if __name__ == "__main__":
    unittest.main()
