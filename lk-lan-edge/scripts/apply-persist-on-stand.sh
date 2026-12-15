#!/usr/bin/env bash
set -euo pipefail
COMPOSE_DIR=/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy
HOME_EDGE=/home/administrator/medkvadrat/lk-lan-edge

mkdir -p "${COMPOSE_DIR}/lk-lan-edge/scripts" "${HOME_EDGE}/scripts"

# Main compose + deploy helpers (do NOT touch .env)
cp -f /tmp/mk-deploy/docker-compose.yml "${COMPOSE_DIR}/docker-compose.yml"
cp -f /tmp/mk-deploy/deploy.sh "${COMPOSE_DIR}/deploy.sh"
cp -f /tmp/mk-deploy/.env.example "${COMPOSE_DIR}/.env.example"
chmod +x "${COMPOSE_DIR}/deploy.sh"

# Edge tree (home + runner copy used by staff-dash volume)
for f in staff-dash-nginx.conf docker-compose.api-dash-proxy.yml docker-compose.staff-dash.yml README.md; do
  cp -f "/tmp/mk-edge/$f" "${HOME_EDGE}/$f"
  cp -f "/tmp/mk-edge/$f" "${COMPOSE_DIR}/lk-lan-edge/$f"
done
for f in start-staff-dash-proxy.sh install-on-stand.sh start-edge.sh verify-edge.sh stand-status.sh probe-staff-dash.sh check-env-invariants.sh; do
  sed -i 's/\r$//' "/tmp/mk-edge/scripts/$f"
  cp -f "/tmp/mk-edge/scripts/$f" "${HOME_EDGE}/scripts/$f"
  cp -f "/tmp/mk-edge/scripts/$f" "${COMPOSE_DIR}/lk-lan-edge/scripts/$f"
  chmod +x "${HOME_EDGE}/scripts/$f" "${COMPOSE_DIR}/lk-lan-edge/scripts/$f"
done
if [[ -f /tmp/mk-deploy/lan-edge-activation.md ]]; then
  mkdir -p "${COMPOSE_DIR}/docs/lk" "${HOME_EDGE}/../docs/lk" 2>/dev/null || true
  cp -f /tmp/mk-deploy/lan-edge-activation.md "${COMPOSE_DIR}/docs/lk/lan-edge-activation.md" 2>/dev/null || true
fi

# Recreate api-gateway (CIDR default) + staff-dash under main project
cd "${COMPOSE_DIR}"
# Stop edge-local project container if it owns the name, then adopt into main project.
docker rm -f medkvadrat-staff-dash-proxy >/dev/null 2>&1 || true
docker compose up -d api-gateway staff-dash-proxy
sleep 3
docker exec medkvadrat-api-gateway printenv DASHBOARD_ALLOWED_CIDRS
docker ps --format '{{.Names}} {{.Status}}' | awk '/api-gateway|staff-dash/'
ss -lnt | awk '/8082/ {print "listen", $4}'
curl -sS -o /dev/null -w 'lan_login:%{http_code}\n' http://192.168.2.104:8082/dashboard/login || true
curl -sS -o /dev/null -w 'lan_api:%{http_code}\n' http://192.168.2.104:8082/api/health || true
curl -sS -o /tmp/h.json -w 'loop_health:%{http_code}\n' http://127.0.0.1:8082/api/health || true
python3 - <<'PY'
import json
from pathlib import Path
p=Path('/tmp/h.json')
if p.exists() and p.stat().st_size:
  d=json.loads(p.read_text() or '{}'); x=d.get('data') or {}
  print('api', x.get('api'), 'medialog', x.get('medialog'))
PY
rm -f /tmp/h.json
echo "persist_applied 1"
