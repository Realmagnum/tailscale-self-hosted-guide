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
    print("FAIL|config.yaml contains demo IP 198.51.100.1")
else:
    print("PASS|config.yaml has no demo IP 198.51.100.1")

if re.search(r"(?m)^\s*verify_clients:\s*true\s*$", text):
    print("PASS|derp.server.verify_clients is enabled")
else:
    print("FAIL|derp.server.verify_clients: true not found in config.yaml")

m_tp = re.search(r"(?ms)^\s*trusted_proxies:\s*(?:\[([^\]]*)\]|(?:\n((?:\s*-\s*[^\n]+\n?)*)))", text)
if m_tp:
    raw_tp = (m_tp.group(1) if m_tp.group(1) is not None else m_tp.group(2)) or ""
    proxies = [p.strip(" '\"") for p in re.findall(r"[^\s,\[\]-]+", raw_tp) if p.strip(" '\"")]
    if not proxies:
        print("WARN|trusted_proxies is empty in config.yaml")
    elif any(re.search(r"/(?:[0-9]|1[0-6])$", p) for p in proxies):
        print("WARN|trusted_proxies includes /16 or broader subnet; narrow to proxy /32 IP")
    else:
        print("PASS|trusted_proxies is configured")
else:
    print("WARN|trusted_proxies not found or empty in config.yaml")

if re.search(r"(?ms)^\s*logtail:\s*(?:\{\s*enabled:\s*false\s*\}|\n\s*enabled:\s*false\b)", text):
    print("PASS|logtail.enabled is false")
else:
    print("WARN|logtail.enabled: false not confirmed")

if re.search(r"(?ms)^\s*auto_update:\s*(?:\{\s*enabled:\s*false\s*\}|\n\s*enabled:\s*false\b)", text):
    print("PASS|auto_update.enabled is false")
else:
    print("WARN|auto_update.enabled: false not confirmed")
PY
)
  else
    warn "python3 not available; skipping structural config.yaml checks"
  fi
else
  fail "missing $CFG"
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
    print(f"FAIL|acl.hujson failed JSON parse: {exc}")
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
    print("FAIL|acl.hujson contains * -> * grant")
elif broad_member:
    print("WARN|acl.hujson contains broad autogroup:member/* or wildcard dst grant")
else:
    print("PASS|acl.hujson parsed cleanly without * -> * rule")
PY
)
  fi
else
  fail "missing $ACL"
fi

for dir_path in "$DATA_DIR" "$RUN_DIR"; do
  if [ -d "$dir_path" ]; then
    mode=$(stat -c '%a' "$dir_path" 2>/dev/null || stat -f '%Lp' "$dir_path" 2>/dev/null || echo "")
    if [ "$mode" = "700" ]; then
      pass "$dir_path permissions are 700"
    else
      warn "$dir_path permissions are '$mode' (expected 700)"
    fi
  else
    warn "missing $dir_path"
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
      pass "$(basename "$sec_file") permissions are $kmode"
    else
      fail "$(basename "$sec_file") permissions are '$kmode' (expected 600)"
    fi
  fi
done

if [ -f "$HP_CFG" ]; then
  if grep -q '<32-char-random-secret>' "$HP_CFG"; then
    fail "headplane/config.yaml still contains placeholder cookie_secret"
  else
    pass "headplane/config.yaml cookie_secret is customized"
  fi
  if grep -Eqzo 'integration:\s*\n\s*docker:\s*\n\s*enabled:\s*true' "$HP_CFG" 2>/dev/null; then
    fail "headplane/config.yaml has integration.docker.enabled: true"
  fi
fi

if command -v ss >/dev/null 2>&1; then
  if ss -lun 2>/dev/null | grep -q ':3478[[:space:]]'; then
    pass "STUN 3478/udp is listening"
  else
    warn "STUN 3478/udp is not listening locally"
  fi
  for port in 8080 9090 50443 3000 53; do
    non_local=$(ss -lntuH 2>/dev/null | awk -v p=":$port" '$5 ~ p"$" {print $5}' | grep -Ev '^(127\.|\[::1\]|100\.(6[4-9]|[7-9][0-9]|1[0-1][0-9]|12[0-7])\.|\[fd7a:115c:a1e0:)' || true)
    if [ -n "$non_local" ]; then
      fail "internal port $port is bound to non-loopback/non-tailnet address: $non_local"
    else
      pass "internal port $port is not exposed on non-local interfaces"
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
