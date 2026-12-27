#!/usr/bin/env bash
# Read-only аудит Security Gate для хаба Headscale.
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
    fail "config.yaml содержит демо-IP 198.51.100.1"
  else
    pass "в config.yaml нет демо-IP 198.51.100.1"
  fi
  if grep -q 'verify_clients:[[:space:]]*true' "$CFG"; then
    pass "derp.server.verify_clients включён"
  else
    fail "в config.yaml не найден derp.server.verify_clients: true"
  fi
  if grep -q 'trusted_proxies:' "$CFG"; then
    pass "trusted_proxies настроен"
  else
    warn "trusted_proxies не найден в config.yaml"
  fi
  if grep -q 'enabled:[[:space:]]*false' "$CFG"; then
    pass "присутствуют флаги отключения logtail/auto_update"
  fi
else
  fail "отсутствует $CFG"
fi

if [ -f "$ACL" ]; then
  if grep -Eq '"src"[[:space:]]*:[[:space:]]*\["\*"\]' "$ACL" && grep -Eq '"dst"[[:space:]]*:[[:space:]]*\["\*"\]' "$ACL"; then
    fail "в acl.hujson обнаружено правило * -> *"
  else
    pass "acl.hujson присутствует и без правила * -> *"
  fi
else
  fail "отсутствует $ACL"
fi

if [ -d "$DATA_DIR" ]; then
  mode=$(stat -c '%a' "$DATA_DIR" 2>/dev/null || stat -f '%Lp' "$DATA_DIR" 2>/dev/null || echo "")
  if [ "$mode" = "700" ]; then
    pass "права на $DATA_DIR равны 700"
  else
    warn "права на $DATA_DIR равны '$mode' (ожидалось 700)"
  fi
  for k in "$DATA_DIR/noise_private.key" "$DATA_DIR/derp_server_private.key"; do
    if [ -f "$k" ]; then
      kmode=$(stat -c '%a' "$k" 2>/dev/null || stat -f '%Lp' "$k" 2>/dev/null || echo "")
      if [ "$kmode" = "600" ]; then
        pass "права на $(basename "$k") равны 600"
      else
        fail "права на $(basename "$k") равны '$kmode' (ожидалось 600)"
      fi
    fi
  done
else
  warn "отсутствует $DATA_DIR"
fi

if command -v ss >/dev/null 2>&1; then
  if ss -lun 2>/dev/null | grep -q ':3478[[:space:]]'; then
    pass "STUN 3478/udp слушает"
  else
    warn "STUN 3478/udp локально не слушает"
  fi
  for port in 8080 9090 50443 3000 53; do
    if ss -lntu 2>/dev/null | grep -Eq "(0\.0\.0\.0|\[::\]|\*):${port}[[:space:]]"; then
      fail "внутренний порт $port слушает на wildcard-адресе"
    else
      pass "внутренний порт $port не открыт на wildcard"
    fi
  done
else
  warn "команда ss недоступна; проверка сокетов пропущена"
fi

if [ "$CHECK_REMOTE" = "1" ]; then
  if [ "$HEADSCALE_URL" = "https://hs.example.com" ]; then
    warn "HEADSCALE_URL оставлен по умолчанию; передайте HEADSCALE_URL=https://ваш-хаб для проверки /health и /derp/probe"
  elif command -v curl >/dev/null 2>&1; then
    if curl -fsS "$HEADSCALE_URL/health" 2>/dev/null | grep -q '"pass"'; then
      pass "$HEADSCALE_URL/health вернул pass"
    else
      fail "проверка $HEADSCALE_URL/health не пройдена"
    fi
    code=$(curl -fsS -o /dev/null -w '%{http_code}' "$HEADSCALE_URL/derp/probe" 2>/dev/null || echo "000")
    if [ "$code" = "200" ]; then
      pass "$HEADSCALE_URL/derp/probe вернул 200"
    else
      fail "$HEADSCALE_URL/derp/probe вернул $code (ожидалось 200)"
    fi
  else
    warn "curl недоступен; внешние проверки пропущены"
  fi
fi

printf '\nИтого: ошибок — %d, предупреждений — %d\n' "$FAILS" "$WARNS"
[ "$FAILS" -eq 0 ]
