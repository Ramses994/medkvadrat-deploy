#!/usr/bin/env bash
# Start LAN staff-dashboard proxy ( /dashboard only → 127.0.0.1:8082 ).
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "${EDGE_DIR}"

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

docker compose -f docker-compose.staff-dash.yml up -d --force-recreate
docker exec medkvadrat-staff-dash-proxy nginx -t
echo "staff_dash_proxy_up 1"
ss -lnt | awk '/8082/ {print "listen", $4}'
