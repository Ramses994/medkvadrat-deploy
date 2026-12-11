#!/usr/bin/env bash
# Start HAProxy SNI + nginx TLS terminator after certs exist and cc-files is on :7443.
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "${EDGE_DIR}"
CHECK_PY="${EDGE_DIR}/scripts/lib-cert-check.py"

# Windows checkouts / scp can leave CRLF; strip before bind-mount into Linux images.
find "${EDGE_DIR}" -maxdepth 2 -type f \( -name '*.sh' -o -name '*.cfg' -o -name '*.conf' -o -name '*.yml' -o -name '*.py' \) -print0 \
  | xargs -0 -r sed -i 's/\r$//'
find "${EDGE_DIR}/scripts" -type f -name '*.sh' -exec chmod +x {} \; 2>/dev/null || true

if [[ ! -f certs/fullchain.pem || ! -f certs/privkey.pem ]]; then
  echo "certs_missing"
  exit 2
fi
python3 "${CHECK_PY}" certs

# Ensure container root can traverse certs dir even if umask left it 0700.
chmod 755 certs || true
chmod 644 certs/fullchain.pem || true
chmod 600 certs/privkey.pem || true

if ! ss -lnt | grep -q '127.0.0.1:7443'; then
  echo "cc_files_7443_missing_run_rebind_first"
  exit 3
fi

if ss -lnt | grep -q '192.168.2.104:443'; then
  # If our haproxy is not yet up, 443 must be free.
  if ! docker inspect medkvadrat-lk-lan-haproxy >/dev/null 2>&1; then
    echo "stand_443_busy_rebind_cc_files_first"
    exit 4
  fi
fi

if ! ss -lnt | grep -q '127.0.0.1:8082'; then
  echo "api_loopback_missing"
  exit 5
fi
if ! ss -lnt | grep -qE '(:8083\s)|(\*:8083)'; then
  # published docker port may show 0.0.0.0:8083
  if ! ss -lnt | grep -q ':8083'; then
    echo "web_8083_missing"
    exit 6
  fi
fi

mkdir -p logs
docker compose -f docker-compose.yml up -d --force-recreate
sleep 2
docker exec medkvadrat-lk-lan-nginx nginx -t
docker exec medkvadrat-lk-lan-haproxy haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg
echo "edge_up 1"

# Staff dashboard LAN front is independent of TLS edge; keep it up across edge restarts.
if [[ -x "${EDGE_DIR}/scripts/start-staff-dash-proxy.sh" ]]; then
  bash "${EDGE_DIR}/scripts/start-staff-dash-proxy.sh" || echo "staff_dash_proxy_warn"
fi

# Confirm ownership after start
sleep 1
ss -lnt | awk '/192.168.2.104:443|127.0.0.1:10443|127.0.0.1:7443|127.0.0.1:8082|:8083|:80 / {print "listen", $4}'
if ! ss -lnt | grep -q '192.168.2.104:443'; then
  echo "stand_443_not_listening"
  exit 7
fi
if ! ss -lnt | grep -q '127.0.0.1:10443'; then
  echo "tls_terminator_missing"
  exit 8
fi
echo "start_ok 1"
