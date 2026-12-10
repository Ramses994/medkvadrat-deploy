#!/usr/bin/env bash
# Start LAN staff-dashboard proxy ( /dashboard only → 127.0.0.1:8082 ).
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "${EDGE_DIR}"

# Stand compose checkout used by the deploy runner (override via COMPOSE_DIR).
COMPOSE_DIR="${COMPOSE_DIR:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy}"

if ! ss -lnt | grep -q '127.0.0.1:8082'; then
  echo "api_loopback_missing"
  exit 2
fi

# Must not collide with a full api-gateway publish on the LAN address.
if ss -lnt | grep -q '192.168.2.104:8082'; then
  if ! docker inspect medkvadrat-staff-dash-proxy >/dev/null 2>&1; then
    echo "stand_8082_busy"
    exit 3
  fi
fi

# Peer after loopback publish is docker-bridge; expand dashboard CIDR without touching .env.
if [[ -f "${COMPOSE_DIR}/docker-compose.yml" ]]; then
  cp -f "${EDGE_DIR}/docker-compose.api-dash-proxy.yml" "${COMPOSE_DIR}/docker-compose.api-dash-proxy.yml"
  docker compose \
    -f "${COMPOSE_DIR}/docker-compose.yml" \
    -f "${COMPOSE_DIR}/docker-compose.api-dash-proxy.yml" \
    up -d api-gateway
  echo "api_dash_cidr_proxy 1"
else
  echo "compose_dir_missing"
  exit 4
fi

docker compose -f docker-compose.staff-dash.yml up -d --force-recreate
docker exec medkvadrat-staff-dash-proxy nginx -t
echo "staff_dash_proxy_up 1"
ss -lnt | awk '/8082/ {print "listen", $4}'
