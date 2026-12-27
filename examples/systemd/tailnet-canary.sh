#!/usr/bin/env bash
# Data-plane canary monitor using `tailscale ping --tsmp`.
set -u

CANARY_PEERS="${CANARY_PEERS:-}"
FAIL_THRESHOLD="${FAIL_THRESHOLD:-2}"
STATE_DIR="${STATE_DIR:-/var/lib/tailnet-canary}"
WEBHOOK_URL="${WEBHOOK_URL:-}"
WEBHOOK_TOKEN="${WEBHOOK_TOKEN:-}"
TS="${TS:-tailscale}"

if [ -z "$CANARY_PEERS" ]; then
  printf 'ERROR: set CANARY_PEERS="100.64.0.2 100.64.0.3"\n' >&2
  exit 2
fi

mkdir -p "$STATE_DIR"

send_webhook() {
  local msg="$1"
  [ -z "$WEBHOOK_URL" ] && return 0
  if [ -n "$WEBHOOK_TOKEN" ]; then
    curl -fsS -H "Authorization: Bearer $WEBHOOK_TOKEN" -d "$msg" "$WEBHOOK_URL" >/dev/null || true
  else
    curl -fsS -d "$msg" "$WEBHOOK_URL" >/dev/null || true
  fi
}

exit_code=0
for peer in $CANARY_PEERS; do
  safe_peer="${peer//[^a-zA-Z0-9._-]/_}"
  state_file="$STATE_DIR/$safe_peer.fails"
  prev_fails=0
  [ -f "$state_file" ] && prev_fails=$(cat "$state_file" 2>/dev/null || echo 0)

  if "$TS" ping --tsmp -c 1 --timeout 4s "$peer" >/dev/null 2>&1; then
    if [ "$prev_fails" -ge "$FAIL_THRESHOLD" ]; then
      send_webhook "RECOVERED: tailscale ping --tsmp $peer"
    fi
    echo 0 > "$state_file"
  else
    new_fails=$((prev_fails + 1))
    echo "$new_fails" > "$state_file"
    if [ "$new_fails" -ge "$FAIL_THRESHOLD" ]; then
      send_webhook "ALERT: tailscale ping --tsmp $peer failed ($new_fails consecutive)"
      exit_code=1
    fi
  fi
done

exit "$exit_code"
