#!/usr/bin/env bash
# Safe stand status — counters/classes only.
set -euo pipefail
echo "=== listeners ==="
ss -lnt | awk '
  $4 ~ /:443$/ {print "p443", $4}
  $4 ~ /:7443$/ {print "p7443", $4}
  $4 ~ /:10443$/ {print "p10443", $4}
  $4 ~ /:8082$/ {print "p8082", $4}
  $4 ~ /:8083$/ {print "p8083", $4}
  $4 ~ /:80$/ {print "p80", $4}
'
echo "=== ctr ==="
docker ps -a --format '{{.Names}} {{.Status}}' | awk '/api-gateway|staff-dash|patient-web|lk-lan|cc-files|zabbix-web/'
echo "=== cidr ==="
docker exec medkvadrat-api-gateway printenv DASHBOARD_ALLOWED_CIDRS 2>/dev/null || echo missing
echo "=== key ==="
test -f "$HOME/.ssh/lk_vps_deploy" && echo vps_key_present || echo vps_key_missing
test -f "$HOME/.ssh/lk_vps_deploy.pub" && echo vps_pub_present || echo vps_pub_missing
echo "=== sudo ==="
if sudo -n true 2>/dev/null; then echo sudo_nopass ok; else echo sudo_nopass need_password; fi
echo "=== dash probes ==="
for p in / /dashboard/login /dashboard/data /api/health; do
  code=$(curl -sS -o /dev/null -w '%{http_code}' "http://192.168.2.104:8082${p}" || echo err)
  echo "lan ${p} ${code}"
done
curl -sS -o /tmp/h.json -w 'loop_health %{http_code}\n' http://127.0.0.1:8082/api/health || true
python3 - <<'PY'
import json
from pathlib import Path
p=Path('/tmp/h.json')
if p.exists() and p.stat().st_size:
  d=json.loads(p.read_text() or '{}'); x=d.get('data') or {}
  print('api', x.get('api'), 'medialog', x.get('medialog'))
PY
rm -f /tmp/h.json
