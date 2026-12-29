#!/usr/bin/env bash
# Encrypted Headscale backup (sqlite3 .backup + PRAGMA integrity_check + age).
set -euo pipefail
umask 077

DEST="${DEST:-/var/backups/headscale}"
HEADSCALE_DIR="${HEADSCALE_DIR:-/opt/headscale}"
AGE_PUBKEY="${AGE_PUBKEY:-age1YOUR_PUBLIC_KEY_HERE}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

if [ -z "$AGE_PUBKEY" ] || [ "$AGE_PUBKEY" = "age1YOUR_PUBLIC_KEY_HERE" ]; then
  printf 'ERROR: set a valid AGE_PUBKEY\n' >&2
  exit 1
fi

STAMP="$(date +%F-%H%M)"
TMPDIR="$(mktemp -d)"
STAGE="$DEST/.headscale-$STAMP.tar.gz.age.tmp"
trap 'rm -rf "$TMPDIR" "$STAGE"' EXIT

mkdir -p "$DEST"
chmod 700 "$DEST"

sqlite3 "$HEADSCALE_DIR/data/db.sqlite" ".backup '$TMPDIR/db.sqlite'"
sqlite3 "$TMPDIR/db.sqlite" "PRAGMA integrity_check;" | grep -qx ok

cfg_files=(config.yaml acl.hujson)
for opt in oidc_secret derp.yaml extra-records.json; do
  [ -f "$HEADSCALE_DIR/config/$opt" ] && cfg_files+=("$opt")
done

data_files=(noise_private.key)
[ -f "$HEADSCALE_DIR/data/derp_server_private.key" ] && data_files+=(derp_server_private.key)

tar -czf - \
  -C "$TMPDIR" db.sqlite \
  -C "$HEADSCALE_DIR/config" "${cfg_files[@]}" \
  -C "$HEADSCALE_DIR/data" "${data_files[@]}" \
  | age -r "$AGE_PUBKEY" > "$STAGE"

mv "$STAGE" "$DEST/headscale-$STAMP.tar.gz.age"

find "$DEST" -type f -name 'headscale-*.tar.gz.age' -mtime +"$RETENTION_DAYS" -delete
printf 'Backup written: %s/headscale-%s.tar.gz.age\n' "$DEST" "$STAMP"
