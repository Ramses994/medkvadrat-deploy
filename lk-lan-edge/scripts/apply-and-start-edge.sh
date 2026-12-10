#!/usr/bin/env bash
set -euo pipefail
EDGE=/opt/medkvadrat/lk-lan-edge
HOME_EDGE="${HOME}/medkvadrat/lk-lan-edge"
SRC=/tmp/mk-edge-fix

for d in "${EDGE}" "${HOME_EDGE}"; do
  mkdir -p "${d}/scripts"
  cp -f "${SRC}/docker-compose.yml" "${SRC}/haproxy.cfg" "${SRC}/nginx.conf" "${d}/"
  cp -f "${SRC}/start-edge.sh" "${SRC}/verify-edge.sh" "${SRC}/sync-certs-from-vps.sh" "${d}/scripts/"
  sed -i 's/\r$//' \
    "${d}/docker-compose.yml" "${d}/haproxy.cfg" "${d}/nginx.conf" \
    "${d}/scripts/start-edge.sh" "${d}/scripts/verify-edge.sh" "${d}/scripts/sync-certs-from-vps.sh"
  chmod +x "${d}/scripts/"*.sh
done

# Do not overwrite cert PEM bodies — only tighten directory traverse for the binder.
chmod 755 "${EDGE}/certs" || true
chmod 644 "${EDGE}/certs/fullchain.pem" || true
chmod 600 "${EDGE}/certs/privkey.pem" || true

cd "${EDGE}"
bash scripts/start-edge.sh
echo "=== verify ==="
bash scripts/verify-edge.sh
