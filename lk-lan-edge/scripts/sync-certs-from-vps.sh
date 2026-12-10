#!/usr/bin/env bash
# Pull LE fullchain+privkey from VPS over Tailscale SSH, validate, atomically activate.
#
# Usage:
#   bash scripts/sync-certs-from-vps.sh <user>@<vps-tailscale-ipv4>
# Env:
#   LK_VPS_SSH_KEY   default ~/.ssh/lk_vps_deploy
#   LK_VPS_CERT_DIR  default /etc/letsencrypt/live/lk.medkvadrat.ru
set -euo pipefail

EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CERT_DIR="${EDGE_DIR}/certs"
STAGE="${EDGE_DIR}/certs.staging"
BACKUP="${EDGE_DIR}/certs.prev"
SSH_TARGET="${1:-${LK_VPS_SSH:-}}"
SSH_KEY="${LK_VPS_SSH_KEY:-${HOME}/.ssh/lk_vps_deploy}"
REMOTE_DIR="${LK_VPS_CERT_DIR:-/etc/letsencrypt/live/lk.medkvadrat.ru}"
CHECK_PY="${EDGE_DIR}/scripts/lib-cert-check.py"

if [[ -z "${SSH_TARGET}" ]]; then
  echo "missing_ssh_target"
  exit 2
fi
if [[ ! -f "${SSH_KEY}" ]]; then
  echo "missing_ssh_key"
  exit 3
fi
chmod 600 "${SSH_KEY}" || true

umask 077
rm -rf "${STAGE}"
mkdir -p "${STAGE}" "${CERT_DIR}"

# Probe SSH first (no remote command output beyond ok).
if ! ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 \
  "${SSH_TARGET}" "test -r '${REMOTE_DIR}/fullchain.pem' && test -r '${REMOTE_DIR}/privkey.pem' && echo ok" \
  | grep -qx ok; then
  echo "remote_certs_unreadable"
  echo "hint_use_root_or_acl"
  exit 8
fi

scp -i "${SSH_KEY}" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 \
  "${SSH_TARGET}:${REMOTE_DIR}/fullchain.pem" \
  "${SSH_TARGET}:${REMOTE_DIR}/privkey.pem" \
  "${STAGE}/"

python3 "${CHECK_PY}" "${STAGE}"
chmod 644 "${STAGE}/fullchain.pem"
chmod 600 "${STAGE}/privkey.pem"

if [[ -f "${CERT_DIR}/fullchain.pem" && -f "${CERT_DIR}/privkey.pem" ]]; then
  rm -rf "${BACKUP}"
  mkdir -p "${BACKUP}"
  cp -a "${CERT_DIR}/fullchain.pem" "${CERT_DIR}/privkey.pem" "${BACKUP}/"
  echo "prev_backup 1"
fi

# Stage → live only after validation succeeded.
mkdir -p "${CERT_DIR}"
chmod 755 "${CERT_DIR}" || true
mv -f "${STAGE}/fullchain.pem" "${CERT_DIR}/fullchain.pem"
mv -f "${STAGE}/privkey.pem" "${CERT_DIR}/privkey.pem"
chmod 644 "${CERT_DIR}/fullchain.pem"
chmod 600 "${CERT_DIR}/privkey.pem"
chmod 755 "${CERT_DIR}" || true
rmdir "${STAGE}" 2>/dev/null || rm -rf "${STAGE}"
echo "certs_installed 1"

if docker inspect medkvadrat-lk-lan-nginx >/dev/null 2>&1; then
  if docker exec medkvadrat-lk-lan-nginx nginx -t; then
    docker exec medkvadrat-lk-lan-nginx nginx -s reload
    echo "edge_reload 1"
  else
    echo "edge_nginx_t_failed 1"
    if [[ -f "${BACKUP}/fullchain.pem" && -f "${BACKUP}/privkey.pem" ]]; then
      cp -a "${BACKUP}/fullchain.pem" "${BACKUP}/privkey.pem" "${CERT_DIR}/"
      echo "restored_prev 1"
      docker exec medkvadrat-lk-lan-nginx nginx -t && docker exec medkvadrat-lk-lan-nginx nginx -s reload || true
    fi
    exit 7
  fi
else
  echo "edge_not_running 1"
fi
