#!/usr/bin/env bash
# Safe status classes only — no response bodies with PII in stdout.
set -euo pipefail
echo "cidr $(docker exec medkvadrat-api-gateway printenv DASHBOARD_ALLOWED_CIDRS 2>/dev/null || echo missing)"
echo "ports:"
ss -lnt | awk '/8082|8083|:80 / {print $4}'
echo "ctr:"
docker ps --format '{{.Names}} {{.Status}}' | awk '/api-gateway|staff-dash|patient-web|zabbix-web/'

probe_lan() {
  local path="$1"
  local tmp hdr http redir kind
  tmp=$(mktemp)
  hdr=$(mktemp)
  http=$(curl -sS -D "$hdr" -o "$tmp" -w '%{http_code}' "http://192.168.2.104:8082${path}" || echo err)
  redir=$(awk 'tolower($1)=="location:"{print $2; exit}' "$hdr" | tr -d '\r')
  kind=$(python3 - "$tmp" <<'PY'
from pathlib import Path
import sys
b = Path(sys.argv[1]).read_bytes()
if b.strip()[:1] == b'{':
    print('json')
elif b'<form' in b.lower():
    print('form')
elif b'<html' in b.lower() or b'<!doctype' in b.lower():
    print('html')
else:
    print('other')
PY
)
  echo "lan ${path} http=${http} kind=${kind} redir=${redir:-none}"
  rm -f "$tmp" "$hdr"
}

probe_lan /
probe_lan /dashboard
probe_lan /dashboard/login
probe_lan /dashboard/pilot-lk
probe_lan /api/health
probe_lan /api/me/visits

curl -sS -o /tmp/h.json -w 'loop_health:%{http_code}\n' http://127.0.0.1:8082/api/health || true
python3 - <<'PY'
import json
from pathlib import Path
p = Path('/tmp/h.json')
if p.exists() and p.stat().st_size:
    d = json.loads(p.read_text() or '{}')
    x = d.get('data') or {}
    print('api', x.get('api'), 'medialog', x.get('medialog'))
PY
curl -sS -o /dev/null -w 'web_healthz:%{http_code}\n' http://127.0.0.1:8083/healthz || true
curl -sS -o /dev/null -w 'zabbix80:%{http_code}\n' http://127.0.0.1/ || true

docker logs medkvadrat-api-gateway --since 30m 2>&1 | python3 - <<'PY'
import sys, re
text = sys.stdin.read()
patterns = {
  'email_like': re.compile(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
  'phone_like': re.compile(r'(?<!\d)(?:\+?7|8)\d{10}(?!\d)'),
  'abs_path': re.compile(r'(?:/home/|/var/|/opt/|C:\\\\)'),
}
print('log_lines', len(text.splitlines()))
for name, rx in patterns.items():
    print('log_' + name, len(rx.findall(text)))
PY
rm -f /tmp/h.json
