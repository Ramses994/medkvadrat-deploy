#!/usr/bin/env bash
# Post-activation checks. Safe classes/counters only.
set -euo pipefail

HOST_LAN="192.168.2.104"
SNI="lk.medkvadrat.ru"
ENVF="${COMPOSE_ENV:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy/.env}"

echo "=== listeners ==="
ss -lnt | awk -v lan="$HOST_LAN" '
  $4 == lan ":443" {print "listen_stand_443 ok"}
  $4 == "127.0.0.1:7443" {print "listen_cc_7443 ok"}
  $4 == "127.0.0.1:8082" {print "listen_api_loop ok"}
  $4 == "127.0.0.1:10443" {print "listen_tls_term ok"}
  $4 ~ /:8083$/ {print "listen_web_8083 ok"}
  $4 == "0.0.0.0:80" || $4 == "*:80" {print "listen_http_80 ok"}
'

echo "=== containers ==="
for c in medkvadrat-lk-lan-haproxy medkvadrat-lk-lan-nginx medkvadrat-patient-web medkvadrat-api-gateway cc-files-proxy-1 monitoring-zabbix-web-1; do
  if docker inspect "$c" >/dev/null 2>&1; then
    echo "ctr $c $(docker inspect -f '{{.State.Status}}' "$c")"
  else
    echo "ctr $c missing"
  fi
done

echo "=== staff dash proxy ==="
if docker inspect medkvadrat-staff-dash-proxy >/dev/null 2>&1; then
  echo "ctr medkvadrat-staff-dash-proxy $(docker inspect -f '{{.State.Status}}' medkvadrat-staff-dash-proxy)"
else
  echo "ctr medkvadrat-staff-dash-proxy missing"
fi
echo "lan_dash_http $(curl -s -o /dev/null -w "%{http_code}" http://192.168.2.104:8082/dashboard || true)"
echo "lan_dash_login_http $(curl -s -o /dev/null -w "%{http_code}" http://192.168.2.104:8082/dashboard/login || true)"
echo "lan_api_blocked_http $(curl -s -o /dev/null -w "%{http_code}" http://192.168.2.104:8082/api/health || true)"
echo "listen_staff_lan_8082 $(ss -lnt | awk '$4=="192.168.2.104:8082"{print "ok"}')"

echo "=== health ==="
code=$(curl -s -o /tmp/lk_health.json -w "%{http_code}" http://127.0.0.1:8082/api/health || true)
echo "api_health_http $code"
python3 - <<'PY'
import json
from pathlib import Path
p = Path("/tmp/lk_health.json")
if p.exists() and p.stat().st_size:
    d = json.loads(p.read_text() or "{}")
    x = d.get("data") or {}
    print("api", x.get("api"), "medialog", x.get("medialog"))
PY
rm -f /tmp/lk_health.json
echo "web_healthz_http $(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8083/healthz || true)"
echo "zabbix_http80_http $(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1/ || true)"

echo "=== tls_sni ==="
if timeout 8 openssl s_client -connect "${HOST_LAN}:443" -servername "${SNI}" </dev/null 2>/dev/null | grep -q "BEGIN CERTIFICATE"; then
  echo "tls_sni_handshake ok"
else
  echo "tls_sni_handshake fail"
fi

echo "=== env invariants ==="
python3 - "${ENVF}" <<'PY'
from pathlib import Path
import sys
env = {}
p = Path(sys.argv[1])
if p.exists():
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip() or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip().strip("\"'")
print("cookie_secure", env.get("LK_COOKIE_SECURE"))
print("reminder", env.get("REMINDER_ENABLED", "<unset>"))
print("https_origin", any(x.strip().startswith("https://") for x in env.get("LK_WEB_ORIGINS", "").split(",")))
print("db_server_ok", env.get("DB_SERVER") == "192.168.2.229")
print("db_user_ok", env.get("DB_USER") == "svc_patient_api_ro")
PY
