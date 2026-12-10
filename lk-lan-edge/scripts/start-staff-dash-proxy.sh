#!/usr/bin/env bash
# Ensure LAN staff-dashboard proxy ( /dashboard only → 127.0.0.1:8082 ).
# Prefer the main medkvadrat-deploy compose (survives deploy); fall back to edge-only file.
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
COMPOSE_DIR="${COMPOSE_DIR:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy}"

if ! ss -lnt | grep -q '127.0.0.1:8082'; then
  echo "api_loopback_missing"
  exit 2
fi

if [[ -f "${COMPOSE_DIR}/docker-compose.yml" && -f "${COMPOSE_DIR}/lk-lan-edge/staff-dash-nginx.conf" ]]; then
  # Sync nginx conf + ensure CIDR default from main compose (no .env edit).
  mkdir -p "${COMPOSE_DIR}/lk-lan-edge"
  cp -f "${EDGE_DIR}/staff-dash-nginx.conf" "${COMPOSE_DIR}/lk-lan-edge/staff-dash-nginx.conf"
  if [[ -f "${EDGE_DIR}/docker-compose.api-dash-proxy.yml" ]]; then
    cp -f "${EDGE_DIR}/docker-compose.api-dash-proxy.yml" "${COMPOSE_DIR}/docker-compose.api-dash-proxy.yml"
  fi
  cd "${COMPOSE_DIR}"
  if [[ -f docker-compose.api-dash-proxy.yml ]]; then
    docker compose -f docker-compose.yml -f docker-compose.api-dash-proxy.yml up -d api-gateway staff-dash-proxy
  else
    docker compose up -d api-gateway staff-dash-proxy
  fi
  echo "staff_dash_via_main_compose 1"
else
  # Legacy path: edge-local compose only.
  cd "${EDGE_DIR}"
  if ss -lnt | grep -q '192.168.2.104:8082'; then
    if ! docker inspect medkvadrat-staff-dash-proxy >/dev/null 2>&1; then
      echo "stand_8082_busy"
      exit 3
    fi
  fi
  docker compose -f docker-compose.staff-dash.yml up -d --force-recreate
  echo "staff_dash_via_edge_compose 1"
fi

docker exec medkvadrat-staff-dash-proxy nginx -t
echo "staff_dash_proxy_up 1"
ss -lnt | awk '/8082/ {print "listen", $4}'
