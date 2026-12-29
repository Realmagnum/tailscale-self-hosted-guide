#!/usr/bin/env python3
"""Repository integrity validator for tailscale-self-hosted-guide."""

from __future__ import annotations

import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def github_slug(heading: str) -> str:
    text = heading.strip().lower()
    text = re.sub(r"[`*_~]", "", text)
    # Keep unicode word chars, spaces, and hyphens; drop punctuation
    text = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE)
    text = text.replace(" ", "-")
    return text


def collect_anchors(md_path: pathlib.Path) -> set[str]:
    anchors: set[str] = set()
    counts: dict[str, int] = {}
    in_code = False
    for line in md_path.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        m = re.match(r"^#{1,6}\s+(.+)$", line)
        if m:
            base = github_slug(m.group(1))
            idx = counts.get(base, 0)
            counts[base] = idx + 1
            anchors.add(base if idx == 0 else f"{base}-{idx}")
    return anchors


def check_markdown_links() -> list[str]:
    errors: list[str] = []
    anchor_cache: dict[pathlib.Path, set[str]] = {}
    for md in sorted(ROOT.rglob("*.md")):
        text = md.read_text(encoding="utf-8")
        for m in re.finditer(r"\[([^\]]+)\]\(([^)]+)\)", text):
            href = m.group(2).strip()
            if href.startswith(("http://", "https://", "mailto:")):
                continue
            if href.startswith("#"):
                target = md.resolve()
                frag = href[1:]
            else:
                parts = href.split("#", 1)
                target = (md.parent / parts[0]).resolve()
                frag = parts[1] if len(parts) > 1 else ""
                if not target.exists():
                    errors.append(f"Broken link in {md.relative_to(ROOT)}: {href}")
                    continue
            if frag and target.is_file() and target.suffix == ".md":
                if target not in anchor_cache:
                    anchor_cache[target] = collect_anchors(target)
                if frag not in anchor_cache[target]:
                    errors.append(f"Broken anchor in {md.relative_to(ROOT)}: {href}")
    return errors


def check_lf_and_modes() -> list[str]:
    errors: list[str] = []
    proc = subprocess.run(
        ["git", "ls-files", "-s"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    for line in proc.stdout.splitlines():
        if not line.strip():
            continue
        meta, rel = line.split("\t", 1)
        mode = meta.split()[0]
        p = ROOT / rel
        if not p.is_file():
            continue
        if rel.endswith((".sh", ".py")) and mode != "100755":
            errors.append(f"Expected git mode 100755 for {rel}, got {mode}")
        raw = p.read_bytes()
        if b"\r\n" in raw:
            errors.append(f"CRLF line endings found in {rel}")
    return errors


def check_en_ru_parity() -> list[str]:
    errors: list[str] = []
    for rel in ("Headscale.md", "QUICKSTART.md", "AGENTS.md", "CASE_STUDIES.md", "ADVANCED.md", "ALTERNATIVES.md", "GLOSSARY.md"):
        en_h2 = [l for l in (ROOT / rel).read_text(encoding="utf-8").splitlines() if l.startswith("## ")]
        ru_h2 = [l for l in (ROOT / "ru" / rel).read_text(encoding="utf-8").splitlines() if l.startswith("## ")]
        if len(en_h2) != len(ru_h2):
            errors.append(f"H2 heading count mismatch in {rel}: EN={len(en_h2)} vs RU={len(ru_h2)}")
    return errors


def check_examples() -> list[str]:
    errors: list[str] = []
    for hujson in sorted((ROOT / "examples").rglob("*.hujson")):
        raw = hujson.read_text(encoding="utf-8")
        cleaned = re.sub(r"^\s*//.*$", "", raw, flags=re.MULTILINE)
        try:
            json.loads(cleaned)
        except json.JSONDecodeError as exc:
            errors.append(f"Invalid JSON/HuJSON in {hujson.relative_to(ROOT)}: {exc}")
    for cfg in sorted((ROOT / "examples").rglob("config.yaml")):
        if "198.51.100.1" in cfg.read_text(encoding="utf-8"):
            errors.append(f"Demo IP 198.51.100.1 found in {cfg.relative_to(ROOT)}")
    return errors


def check_version_pins() -> list[str]:
    errors: list[str] = []
    for rel in ("README.md", "README_RU.md", "Headscale.md", "ru/Headscale.md", "AGENTS.md", "ru/AGENTS.md"):
        text = (ROOT / rel).read_text(encoding="utf-8")
        for pin in ("0.29.9", "0.8.3", "v0.107.79"):
            if pin not in text:
                errors.append(f"Pinned version {pin} missing in {rel}")
    return errors


def check_shared_scripts() -> list[str]:
    errors: list[str] = []
    en = ROOT / "skills" / "tailscale-ops" / "scripts" / "tailscale-health.sh"
    ru = ROOT / "ru" / "skills" / "tailscale-ops" / "scripts" / "tailscale-health.sh"
    if en.read_bytes() != ru.read_bytes():
        errors.append("Shared script tailscale-health.sh differs between EN and RU")
    return errors


def main() -> int:
    all_errors = (
        check_markdown_links()
        + check_lf_and_modes()
        + check_en_ru_parity()
        + check_examples()
        + check_version_pins()
        + check_shared_scripts()
    )
    if all_errors:
        for err in all_errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1
    print("PASS: links, anchors, LF, git modes, EN/RU parity, and examples validated")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
