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
RUN_DIR="$HEADSCALE_DIR/run"
HP_CFG="$HEADSCALE_DIR/headplane/config.yaml"

if [ -f "$CFG" ]; then
  if command -v python3 >/dev/null 2>&1; then
    while IFS='|' read -r lvl msg; do
      case "$lvl" in
        PASS) pass "$msg" ;;
        WARN) warn "$msg" ;;
        FAIL) fail "$msg" ;;
      esac
    done < <(python3 - "$CFG" <<'PY'
import pathlib, re, sys

lines = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
uncommented = [re.sub(r"\s+#.*$", "", l) for l in lines if not l.lstrip().startswith("#")]
text = "\n".join(uncommented)

if "198.51.100.1" in text:
    print("FAIL|config.yaml содержит демо-IP 198.51.100.1")
else:
    print("PASS|config.yaml без демо-IP 198.51.100.1")

if re.search(r"(?m)^\s*verify_clients:\s*true\s*$", text):
    print("PASS|derp.server.verify_clients включён")
else:
    print("FAIL|derp.server.verify_clients: true не найден в config.yaml")

m_tp = re.search(r"(?ms)^\s*trusted_proxies:\s*(?:\[([^\]]*)\]|(?:\n((?:\s*-\s*[^\n]+\n?)*)))", text)
if m_tp:
    raw_tp = (m_tp.group(1) if m_tp.group(1) is not None else m_tp.group(2)) or ""
    proxies = [p.strip(" '\"") for p in re.findall(r"[^\s,\[\]-]+", raw_tp) if p.strip(" '\"")]
    if not proxies:
        print("WARN|trusted_proxies пуст в config.yaml")
    elif any(re.search(r"/(?:[0-9]|1[0-6])$", p) for p in proxies):
        print("WARN|trusted_proxies содержит /16 или шире; сузьте до /32 IP прокси")
    else:
        print("PASS|trusted_proxies настроен")
else:
    print("WARN|trusted_proxies не найден или пуст в config.yaml")

if re.search(r"(?ms)^\s*logtail:\s*(?:\{\s*enabled:\s*false\s*\}|\n\s*enabled:\s*false\b)", text):
    print("PASS|logtail.enabled=false подтверждён")
else:
    print("WARN|logtail.enabled: false не подтверждён")

if re.search(r"(?ms)^\s*auto_update:\s*(?:\{\s*enabled:\s*false\s*\}|\n\s*enabled:\s*false\b)", text):
    print("PASS|auto_update.enabled=false подтверждён")
else:
    print("WARN|auto_update.enabled: false не подтверждён")
PY
)
  else
    warn "python3 не найден; структурная проверка config.yaml пропущена"
  fi
else
  fail "отсутствует $CFG"
fi

if [ -f "$ACL" ]; then
  if command -v python3 >/dev/null 2>&1; then
    while IFS='|' read -r lvl msg; do
      case "$lvl" in
        PASS) pass "$msg" ;;
        WARN) warn "$msg" ;;
        FAIL) fail "$msg" ;;
      esac
    done < <(python3 - "$ACL" <<'PY'
import json, pathlib, re, sys

raw = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
cleaned = re.sub(r"/\*.*?\*/", "", raw, flags=re.DOTALL)
cleaned = re.sub(r"(?m)//.*$", "", cleaned)
cleaned = re.sub(r",(\s*[}\]])", r"\1", cleaned)
try:
    data = json.loads(cleaned)
except Exception as exc:
    print(f"FAIL|ошибка разбора acl.hujson: {exc}")
    sys.exit(0)

grants = data.get("grants", []) + data.get("acls", [])
bad_star = False
broad_member = False
for g in grants:
    src = set(g.get("src", []))
    dst = set(g.get("dst", []))
    ip = set(g.get("ip", []))
    if "*" in src and ("*" in dst or "*:*" in dst):
        bad_star = True
    if ("autogroup:member" in src and "autogroup:member" in dst and "*" in ip) or "*" in dst:
        broad_member = True

if bad_star:
    print("FAIL|acl.hujson содержит правило * -> *")
elif broad_member:
    print("WARN|acl.hujson содержит широкое правило autogroup:member/* или dst: [*]")
else:
    print("PASS|acl.hujson разобран без правила * -> *")
PY
)
  fi
else
  fail "отсутствует $ACL"
fi

for dir_path in "$DATA_DIR" "$RUN_DIR"; do
  if [ -d "$dir_path" ]; then
    mode=$(stat -c '%a' "$dir_path" 2>/dev/null || stat -f '%Lp' "$dir_path" 2>/dev/null || echo "")
    if [ "$mode" = "700" ]; then
      pass "права на $dir_path равны 700"
    else
      warn "права на $dir_path равны '$mode' (ожидалось 700)"
    fi
  else
    warn "отсутствует $dir_path"
  fi
done

for sec_file in \
  "$DATA_DIR/noise_private.key" \
  "$DATA_DIR/derp_server_private.key" \
  "$HEADSCALE_DIR/config/oidc_secret" \
  "$HP_CFG"; do
  if [ -f "$sec_file" ]; then
    kmode=$(stat -c '%a' "$sec_file" 2>/dev/null || stat -f '%Lp' "$sec_file" 2>/dev/null || echo "")
    if [ "$kmode" = "600" ] || { [ "$sec_file" = "$HP_CFG" ] && [ "$kmode" = "640" ]; }; then
      pass "права на $(basename "$sec_file") равны $kmode"
    else
      fail "права на $(basename "$sec_file") равны '$kmode' (ожидалось 600)"
    fi
  fi
done

if [ -f "$HP_CFG" ]; then
  if grep -q '<32-char-random-secret>' "$HP_CFG"; then
    fail "headplane/config.yaml содержит плейсхолдер cookie_secret"
  else
    pass "cookie_secret в headplane/config.yaml задан"
  fi
  if grep -Eqzo 'integration:\s*\n\s*docker:\s*\n\s*enabled:\s*true' "$HP_CFG" 2>/dev/null; then
    fail "в headplane/config.yaml включён integration.docker.enabled: true"
  fi
fi

if command -v ss >/dev/null 2>&1; then
  if ss -lun 2>/dev/null | grep -q ':3478[[:space:]]'; then
    pass "STUN 3478/udp слушает"
  else
    warn "STUN 3478/udp локально не слушает"
  fi
  for port in 8080 9090 50443 3000 53; do
    non_local=$(ss -lntuH 2>/dev/null | awk -v p=":$port" '$5 ~ p"$" {print $5}' | grep -Ev '^(127\.|\[::1\]|100\.(6[4-9]|[7-9][0-9]|1[0-1][0-9]|12[0-7])\.|\[fd7a:115c:a1e0:)' || true)
    if [ -n "$non_local" ]; then
      fail "внутренний порт $port слушает на нелокальном адресе: $non_local"
    else
      pass "внутренний порт $port не открыт на внешних интерфейсах"
    fi
  done
else
  warn "утилита ss не найдена; проверка сокетов пропущена"
fi

if [ "$CHECK_REMOTE" = "1" ]; then
  if [ "$HEADSCALE_URL" = "https://hs.example.com" ]; then
    warn "HEADSCALE_URL не задан; передайте HEADSCALE_URL=https://your-hub для проверки /health и /derp/probe"
  elif command -v curl >/dev/null 2>&1; then
    if curl -fsS "$HEADSCALE_URL/health" 2>/dev/null | grep -q '"pass"'; then
      pass "$HEADSCALE_URL/health вернул pass"
    else
      fail "проверка $HEADSCALE_URL/health не прошла"
    fi
    code=$(curl -fsS -o /dev/null -w '%{http_code}' "$HEADSCALE_URL/derp/probe" 2>/dev/null || echo "000")
    if [ "$code" = "200" ]; then
      pass "$HEADSCALE_URL/derp/probe вернул 200"
    else
      fail "$HEADSCALE_URL/derp/probe вернул $code (ожидалось 200)"
    fi
  else
    warn "curl не найден; внешние проверки пропущены"
  fi
fi

printf '\nИтого: %d fail, %d warn\n' "$FAILS" "$WARNS"
[ "$FAILS" -eq 0 ]
