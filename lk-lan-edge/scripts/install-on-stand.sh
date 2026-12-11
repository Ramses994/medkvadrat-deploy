#!/usr/bin/env bash
# One-shot stand prep (sudo once for /opt/cc-files rebind + optional /opt install).
# Does NOT sync certs. After this:
#   bash scripts/sync-certs-from-vps.sh <user>@<vps-ts-ip>
#   bash scripts/start-edge.sh
#   bash scripts/verify-edge.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OPT_DST="${LK_LAN_EDGE_ROOT:-/opt/medkvadrat/lk-lan-edge}"

echo "step copy_to_opt"
sudo mkdir -p "${OPT_DST}"
sudo rsync -a \
  --exclude certs/ --exclude certs.prev/ --exclude certs.staging/ --exclude certs.staging-push/ --exclude logs/ \
  "${ROOT}/" "${OPT_DST}/"
sudo mkdir -p "${OPT_DST}/certs" "${OPT_DST}/certs.prev" "${OPT_DST}/certs.staging-push" "${OPT_DST}/logs"
sudo chmod 700 "${OPT_DST}/certs" "${OPT_DST}/certs.prev" "${OPT_DST}/certs.staging-push"
sudo chown -R "$(id -u):$(id -g)" "${OPT_DST}"
chmod +x "${OPT_DST}/scripts/"*.sh
chmod +x "${ROOT}/scripts/"*.sh || true

echo "step rebind_cc_files"
sudo bash "${OPT_DST}/scripts/rebind-cc-files-443.sh"

echo "step api_loopback"
COMPOSE="${COMPOSE_FILE:-/home/administrator/actions-runner-deploy/actions-runner/_work/medkvadrat-deploy/medkvadrat-deploy/docker-compose.yml}"
if [[ -f "${COMPOSE}" ]]; then
  if grep -q '127.0.0.1:8082:8080' "${COMPOSE}"; then
    echo "api_loopback_already 1"
  elif grep -q '"8082:8080"' "${COMPOSE}"; then
    cp -a "${COMPOSE}" "${COMPOSE}.bak-lk-lan-edge"
    sed -i 's/"8082:8080"/"127.0.0.1:8082:8080"/' "${COMPOSE}"
    (cd "$(dirname "${COMPOSE}")" && docker compose up -d --force-recreate api-gateway)
    echo "api_loopback_done 1"
  else
    echo "api_ports_unchanged 1"
  fi
fi

ENVF="$(dirname "${COMPOSE}")/.env"
if [[ -f "${ENVF}" ]]; then
  python3 - "${ENVF}" <<'PY'
from pathlib import Path
import sys
env={}
for line in Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").splitlines():
    if not line.strip() or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    env[k.strip()] = v.strip().strip("\"'")
print("env_cookie_secure", env.get("LK_COOKIE_SECURE"))
print("env_reminder", env.get("REMINDER_ENABLED", "<unset>"))
print("env_https_origin", any(x.strip().startswith("https://") for x in env.get("LK_WEB_ORIGINS", "").split(",")))
print("env_db_ro_user", env.get("DB_USER") == "svc_patient_api_ro")
PY
fi

echo "step staff_dash_proxy"
COMPOSE_DIR="$(dirname "${COMPOSE}")" bash "${ROOT}/scripts/start-staff-dash-proxy.sh" || true

echo "install_prep_done 1"
echo "next_sync_certs"
echo "next_start_edge"
