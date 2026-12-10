#!/usr/bin/env bash
# One-shot stand activation (needs sudo once for /opt/cc-files + optional /opt install).
# Usage: bash install-on-stand.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OPT_DST="${LK_LAN_EDGE_ROOT:-/opt/medkvadrat/lk-lan-edge}"

echo "step copy_to_opt"
sudo mkdir -p "${OPT_DST}"
sudo rsync -a --delete \
  --exclude certs/ --exclude certs.prev/ --exclude certs.staging/ --exclude logs/ \
  "${ROOT}/" "${OPT_DST}/"
sudo mkdir -p "${OPT_DST}/certs" "${OPT_DST}/certs.staging-push" "${OPT_DST}/logs"
sudo chmod 700 "${OPT_DST}/certs" "${OPT_DST}/certs.staging-push"
sudo chown -R "$(id -u):$(id -g)" "${OPT_DST}"
chmod +x "${OPT_DST}/scripts/"*.sh

echo "step rebind_cc_files"
sudo bash "${OPT_DST}/scripts/rebind-cc-files-443.sh"

echo "step api_loopback"
# Best-effort: live compose from actions-runner checkout
COMPOSE="${COMPOSE_FILE:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy/docker-compose.yml}"
if [[ -f "${COMPOSE}" ]] && grep -q '"8082:8080"' "${COMPOSE}"; then
  cp -a "${COMPOSE}" "${COMPOSE}.bak-lk-lan-edge"
  sed -i 's/"8082:8080"/"127.0.0.1:8082:8080"/' "${COMPOSE}"
  (cd "$(dirname "${COMPOSE}")" && docker compose up -d --force-recreate api-gateway)
  echo "api_loopback_done 1"
fi

if [[ ! -f "${OPT_DST}/certs/fullchain.pem" || ! -f "${OPT_DST}/certs/privkey.pem" ]]; then
  echo "certs_missing — run scripts/sync-certs-from-vps.sh after installing ~/.ssh/lk_vps_deploy.pub on the VPS"
  echo "pubkey_path ${HOME}/.ssh/lk_vps_deploy.pub"
  exit 0
fi

echo "step start_edge"
sudo bash "${OPT_DST}/scripts/start-edge.sh"
echo "install_complete 1"
