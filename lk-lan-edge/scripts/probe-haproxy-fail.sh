#!/usr/bin/env bash
set -euo pipefail
docker ps -a --format '{{.Names}} {{.Status}}' | awk '/lk-lan|staff-dash|cc-files-proxy|api-gateway|patient-web|zabbix-web/'
echo "=== listeners ==="
ss -lnt | awk '
  $4 ~ /:443$/ {print "p443", $4}
  $4 ~ /:10443$/ {print "p10443", $4}
  $4 ~ /:7443$/ {print "p7443", $4}
  $4 ~ /:8082$/ {print "p8082", $4}
  $4 ~ /:8083$/ {print "p8083", $4}
  $4 ~ /:80$/ {print "p80", $4}
'
echo "=== inspect ==="
docker inspect medkvadrat-lk-lan-nginx --format 'nginx status={{.State.Status}} capdrop={{json .HostConfig.CapDrop}} ro={{.HostConfig.ReadonlyRootfs}}' || true
docker inspect medkvadrat-lk-lan-haproxy --format 'hap status={{.State.Status}} exit={{.State.ExitCode}} capadd={{json .HostConfig.CapAdd}} capdrop={{json .HostConfig.CapDrop}}' || true
echo "=== hap logs ==="
docker logs medkvadrat-lk-lan-haproxy --tail 30 > /tmp/hap.log 2>&1 || true
python3 - <<'PY'
from pathlib import Path
import re
t=Path('/tmp/hap.log').read_text(encoding='utf-8', errors='replace')
print('lines', len(t.splitlines()))
for ln in [x for x in t.splitlines() if x.strip()][-12:]:
  s=re.sub(r'/[^\s:]+','<path>', ln)
  print('safe', s[:200])
PY
echo "=== who owns 443 ==="
ss -lntp | awk '/:443 /{print}' | sed -E 's|/[^ ]+|<path>|g' || true
