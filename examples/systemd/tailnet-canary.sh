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
  case "$WEBHOOK_URL" in
    https://*) ;;
    *)
      printf 'WARN: WEBHOOK_URL must use https://\n' >&2
      return 1
      ;;
  esac
  if [ -n "$WEBHOOK_TOKEN" ]; then
    safe_token="${WEBHOOK_TOKEN//\"/}"
    safe_token="${safe_token//$'\n'/}"
    safe_token="${safe_token//$'\r'/}"
    if ! printf 'header = "Authorization: Bearer %s"\n' "$safe_token" \
      | curl -fsS --connect-timeout 5 --max-time 10 --config - -d "$msg" "$WEBHOOK_URL" >/dev/null; then
      printf 'WARN: webhook delivery failed\n' >&2
    fi
  else
    if ! curl -fsS --connect-timeout 5 --max-time 10 -d "$msg" "$WEBHOOK_URL" >/dev/null; then
      printf 'WARN: webhook delivery failed\n' >&2
    fi
  fi
}

exit_code=0
for peer in $CANARY_PEERS; do
  safe_peer="${peer//[^a-zA-Z0-9._-]/_}"
  state_file="$STATE_DIR/$safe_peer.fails"
  prev_fails=0
  if [ -f "$state_file" ]; then
    raw_fails=$(cat "$state_file" 2>/dev/null || echo 0)
    [[ "$raw_fails" =~ ^[0-9]+$ ]] && prev_fails="$raw_fails"
  fi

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
