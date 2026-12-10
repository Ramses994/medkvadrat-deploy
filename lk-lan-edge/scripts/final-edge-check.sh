#!/usr/bin/env bash
set -euo pipefail
sleep 20
docker ps --format '{{.Names}} {{.Status}}' | awk '/lk-lan|staff-dash|api-gateway|patient-web|cc-files-proxy|zabbix-web/'
ss -lnt | awk '
  $4=="192.168.2.104:443"{print "lan443"}
  $4=="127.0.0.1:10443"{print "loop10443"}
  $4=="127.0.0.1:7443"{print "loop7443"}
  $4=="127.0.0.1:8082"{print "loop8082"}
  $4=="192.168.2.104:8082"{print "lan8082"}
  $4 ~ /:8083$/{print "web8083"}
  $4 ~ /:80$/{print "http80"}
'
curl -sS -o /dev/null -w 'dash_login:%{http_code}\n' http://192.168.2.104:8082/dashboard/login
curl -sS -o /dev/null -w 'lan_api:%{http_code}\n' http://192.168.2.104:8082/api/health
curl -sS -o /dev/null -w 'web:%{http_code}\n' http://127.0.0.1:8083/healthz
curl -sS -o /tmp/h.json -w 'api:%{http_code}\n' http://127.0.0.1:8082/api/health
python3 - <<'PY'
import json
from pathlib import Path
d=json.loads(Path('/tmp/h.json').read_text() or '{}')
x=d.get('data') or {}
print('api', x.get('api'), 'medialog', x.get('medialog'))
PY
cd /opt/medkvadrat/lk-lan-edge
bash scripts/verify-edge.sh
