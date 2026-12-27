#!/usr/bin/env bash
# Disposable E2E upgrade rehearsal: Headscale 0.29.9 -> TARGET_IMAGE.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_IMAGE="${1:-headscale/headscale:0.30.0-beta.1}"

cleanup() {
  docker compose -f "$DIR/compose.yaml" down -v >/dev/null 2>&1 || true
}
trap cleanup EXIT

export HEADSCALE_IMAGE="headscale/headscale:0.29.9"
docker compose -f "$DIR/compose.yaml" up -d
sleep 5

docker compose -f "$DIR/compose.yaml" exec -T headscale headscale users create e2e
KEY=$(docker compose -f "$DIR/compose.yaml" exec -T headscale headscale preauthkeys create --user 1 --reusable --expiration 1h | tail -n1 | tr -d '\r')

docker compose -f "$DIR/compose.yaml" exec -T node-a tailscale up --login-server=http://headscale:8080 --hostname=node-a --authkey="$KEY"
docker compose -f "$DIR/compose.yaml" exec -T node-b tailscale up --login-server=http://headscale:8080 --hostname=node-b --authkey="$KEY"

BEFORE_NODES=$(docker compose -f "$DIR/compose.yaml" exec -T headscale headscale nodes list --output json)
echo "Before upgrade node count: $(printf '%s' "$BEFORE_NODES" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')"

export HEADSCALE_IMAGE="$TARGET_IMAGE"
docker compose -f "$DIR/compose.yaml" up -d headscale
sleep 5

docker compose -f "$DIR/compose.yaml" exec -T node-a tailscale ping -c 2 node-b
echo "E2E upgrade rehearsal passed for $TARGET_IMAGE"
