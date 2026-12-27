#!/usr/bin/env bash
# Encrypted Headscale backup (sqlite3 .backup + PRAGMA integrity_check + age).
set -euo pipefail

DEST="${DEST:-/var/backups/headscale}"
HEADSCALE_DIR="${HEADSCALE_DIR:-/opt/headscale}"
AGE_PUBKEY="${AGE_PUBKEY:-age1YOUR_PUBLIC_KEY_HERE}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

STAMP="$(date +%F-%H%M)"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

mkdir -p "$DEST"
sqlite3 "$HEADSCALE_DIR/data/db.sqlite" ".backup '$TMPDIR/db.sqlite'"
sqlite3 "$TMPDIR/db.sqlite" "PRAGMA integrity_check;" | grep -qx ok

tar -czf - \
  -C "$TMPDIR" db.sqlite \
  -C "$HEADSCALE_DIR/config" config.yaml acl.hujson \
  -C "$HEADSCALE_DIR/data" noise_private.key derp_server_private.key \
  | age -r "$AGE_PUBKEY" > "$DEST/headscale-$STAMP.tar.gz.age"

find "$DEST" -type f -name 'headscale-*.tar.gz.age' -mtime +"$RETENTION_DAYS" -delete
printf 'Backup written: %s/headscale-%s.tar.gz.age\n' "$DEST" "$STAMP"
