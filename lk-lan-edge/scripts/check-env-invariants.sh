#!/usr/bin/env bash
set -euo pipefail
ENVF="${1:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy/.env}"
COMPOSE="${2:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy/docker-compose.yml}"
python3 - "$ENVF" "$COMPOSE" <<'PY'
from pathlib import Path
import sys
env = {}
p = Path(sys.argv[1])
for line in p.read_text(encoding='utf-8', errors='replace').splitlines():
    if not line.strip() or line.startswith('#') or '=' not in line:
        continue
    k, v = line.split('=', 1)
    env[k.strip()] = v.strip().strip('"\'')
print('cookie_secure', env.get('LK_COOKIE_SECURE'))
print('reminder', env.get('REMINDER_ENABLED', '<unset>'))
print('db_server_ok', env.get('DB_SERVER') == '192.168.2.229')
print('db_user_ok', env.get('DB_USER') == 'svc_patient_api_ro')
print('https_origin', any(x.strip().startswith('https://') for x in env.get('LK_WEB_ORIGINS', '').split(',')))
print('api_bind_loop', '127.0.0.1:8082:8080' in Path(sys.argv[2]).read_text())
print('env_cidr_file', env.get('DASHBOARD_ALLOWED_CIDRS', '<unset>'))
PY
echo "runtime_cidr $(docker exec medkvadrat-api-gateway printenv DASHBOARD_ALLOWED_CIDRS)"
