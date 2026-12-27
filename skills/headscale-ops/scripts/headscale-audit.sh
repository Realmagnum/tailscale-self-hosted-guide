#!/usr/bin/env bash
# Read-only Security Gate audit for a Headscale hub.
set -u

HEADSCALE_DIR="${HEADSCALE_DIR:-/opt/headscale}"
HEADSCALE_URL="${HEADSCALE_URL:-https://hs.example.com}"
CHECK_REMOTE="${CHECK_REMOTE:-1}"

FAILS=0
WARNS=0

pass() { printf '[PASS] %s\n' "$1"; }
warn() { printf '[WARN] %s\n' "$1"; WARNS=$((WARNS + 1)); }
fail() { printf '[FAIL] %s\n' "$1"; FAILS=$((FAILS + 1)); }

CFG="$HEADSCALE_DIR/config/config.yaml"
ACL="$HEADSCALE_DIR/config/acl.hujson"
DATA_DIR="$HEADSCALE_DIR/data"

if [ -f "$CFG" ]; then
  if grep -q '198\.51\.100\.1' "$CFG"; then
    fail "config.yaml contains demo IP 198.51.100.1"
  else
    pass "config.yaml has no demo IP 198.51.100.1"
  fi
  if grep -q 'verify_clients:[[:space:]]*true' "$CFG"; then
    pass "derp.server.verify_clients is enabled"
  else
    fail "derp.server.verify_clients: true not found in config.yaml"
  fi
  if grep -q 'trusted_proxies:' "$CFG"; then
    pass "trusted_proxies is configured"
  else
    warn "trusted_proxies not found in config.yaml"
  fi
  if grep -q 'enabled:[[:space:]]*false' "$CFG"; then
    pass "logtail/auto_update disabled flags present"
  fi
else
  fail "missing $CFG"
fi

if [ -f "$ACL" ]; then
  if grep -Eq '"src"[[:space:]]*:[[:space:]]*\["\*"\]' "$ACL" && grep -Eq '"dst"[[:space:]]*:[[:space:]]*\["\*"\]' "$ACL"; then
    fail "acl.hujson appears to allow * -> *"
  else
    pass "acl.hujson present without * -> * rule"
  fi
else
  fail "missing $ACL"
fi

if [ -d "$DATA_DIR" ]; then
  mode=$(stat -c '%a' "$DATA_DIR" 2>/dev/null || stat -f '%Lp' "$DATA_DIR" 2>/dev/null || echo "")
  if [ "$mode" = "700" ]; then
    pass "$DATA_DIR permissions are 700"
  else
    warn "$DATA_DIR permissions are '$mode' (expected 700)"
  fi
  for k in "$DATA_DIR/noise_private.key" "$DATA_DIR/derp_server_private.key"; do
    if [ -f "$k" ]; then
      kmode=$(stat -c '%a' "$k" 2>/dev/null || stat -f '%Lp' "$k" 2>/dev/null || echo "")
      if [ "$kmode" = "600" ]; then
        pass "$(basename "$k") permissions are 600"
      else
        fail "$(basename "$k") permissions are '$kmode' (expected 600)"
      fi
    fi
  done
else
  warn "missing $DATA_DIR"
fi

if command -v ss >/dev/null 2>&1; then
  if ss -lun 2>/dev/null | grep -q ':3478[[:space:]]'; then
    pass "STUN 3478/udp is listening"
  else
    warn "STUN 3478/udp is not listening locally"
  fi
  for port in 8080 9090 50443 3000 53; do
    if ss -lntu 2>/dev/null | grep -Eq "(0\.0\.0\.0|\[::\]|\*):${port}[[:space:]]"; then
      fail "internal port $port is bound to a wildcard address"
    else
      pass "internal port $port is not bound to wildcard"
    fi
  done
else
  warn "ss command not available; skipping socket checks"
fi

if [ "$CHECK_REMOTE" = "1" ]; then
  if [ "$HEADSCALE_URL" = "https://hs.example.com" ]; then
    warn "HEADSCALE_URL is placeholder; pass HEADSCALE_URL=https://your-hub to check /health and /derp/probe"
  elif command -v curl >/dev/null 2>&1; then
    if curl -fsS "$HEADSCALE_URL/health" 2>/dev/null | grep -q '"pass"'; then
      pass "$HEADSCALE_URL/health returned pass"
    else
      fail "$HEADSCALE_URL/health check failed"
    fi
    code=$(curl -fsS -o /dev/null -w '%{http_code}' "$HEADSCALE_URL/derp/probe" 2>/dev/null || echo "000")
    if [ "$code" = "200" ]; then
      pass "$HEADSCALE_URL/derp/probe returned 200"
    else
      fail "$HEADSCALE_URL/derp/probe returned $code (expected 200)"
    fi
  else
    warn "curl not available; skipping remote checks"
  fi
fi

printf '\nSummary: %d fail(s), %d warning(s)\n' "$FAILS" "$WARNS"
[ "$FAILS" -eq 0 ]
