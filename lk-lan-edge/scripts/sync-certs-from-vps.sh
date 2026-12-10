#!/usr/bin/env bash
# Pull Let's Encrypt material for lk.medkvadrat.ru from the public VPS over Tailscale SSH,
# validate key↔cert match and expiry, then atomically activate for lk-lan-edge.
#
# Prerequisites on srv-zab:
#   ~/.ssh/lk_vps_deploy          private key (mode 600)
#   LK_VPS_SSH=user@<vps-tailscale-ipv4>   (or pass as $1)
# Optional:
#   LK_VPS_CERT_DIR=/etc/letsencrypt/live/lk.medkvadrat.ru
set -euo pipefail

EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CERT_DIR="${EDGE_DIR}/certs"
STAGE="${EDGE_DIR}/certs.staging"
BACKUP="${EDGE_DIR}/certs.prev"
SSH_TARGET="${1:-${LK_VPS_SSH:-}}"
SSH_KEY="${LK_VPS_SSH_KEY:-${HOME}/.ssh/lk_vps_deploy}"
REMOTE_DIR="${LK_VPS_CERT_DIR:-/etc/letsencrypt/live/lk.medkvadrat.ru}"

if [[ -z "${SSH_TARGET}" ]]; then
  echo "missing_ssh_target"
  exit 2
fi
if [[ ! -f "${SSH_KEY}" ]]; then
  echo "missing_ssh_key"
  exit 3
fi

umask 077
rm -rf "${STAGE}"
mkdir -p "${STAGE}" "${CERT_DIR}"

scp -i "${SSH_KEY}" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 \
  "${SSH_TARGET}:${REMOTE_DIR}/fullchain.pem" \
  "${SSH_TARGET}:${REMOTE_DIR}/privkey.pem" \
  "${STAGE}/"

# Never echo cert subjects / SANs; only classes and booleans.
python3 - "${STAGE}" <<'PY'
import sys
import subprocess
from pathlib import Path

stage = Path(sys.argv[1])
full = stage / "fullchain.pem"
key = stage / "privkey.pem"
if not full.is_file() or not key.is_file():
    print("files_missing")
    raise SystemExit(4)
if full.stat().st_size < 100 or key.stat().st_size < 100:
    print("files_too_small")
    raise SystemExit(4)

# Match modulus
pub = subprocess.check_output(["openssl", "x509", "-noout", "-modulus", "-in", str(full)], text=True)
priv = subprocess.check_output(["openssl", "rsa", "-noout", "-modulus", "-in", str(key)], text=True)
if pub.strip() != priv.strip():
    print("modulus_mismatch")
    raise SystemExit(5)
print("modulus_match 1")

# Expiry window (days left)
end = subprocess.check_output(["openssl", "x509", "-noout", "-enddate", "-in", str(full)], text=True)
# enddate=Mon Jan 1 00:00:00 2027 GMT
import datetime as dt
raw = end.strip().split("=", 1)[1]
exp = dt.datetime.strptime(raw, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=dt.timezone.utc)
now = dt.datetime.now(dt.timezone.utc)
days = (exp - now).days
print("days_left", days)
if days < 3:
    print("cert_expiring_soon 1")
    raise SystemExit(6)
print("cert_ok 1")
PY

chmod 640 "${STAGE}/fullchain.pem"
chmod 600 "${STAGE}/privkey.pem"

# Atomic swap with previous backup retained.
if [[ -f "${CERT_DIR}/fullchain.pem" && -f "${CERT_DIR}/privkey.pem" ]]; then
  rm -rf "${BACKUP}"
  mkdir -p "${BACKUP}"
  cp -a "${CERT_DIR}/fullchain.pem" "${CERT_DIR}/privkey.pem" "${BACKUP}/"
  echo "prev_backup 1"
fi

mv -f "${STAGE}/fullchain.pem" "${CERT_DIR}/fullchain.pem"
mv -f "${STAGE}/privkey.pem" "${CERT_DIR}/privkey.pem"
rmdir "${STAGE}" 2>/dev/null || rm -rf "${STAGE}"
echo "certs_installed 1"

# Validate and reload edge if running.
if docker inspect medkvadrat-lk-lan-nginx >/dev/null 2>&1; then
  if docker exec medkvadrat-lk-lan-nginx nginx -t; then
    docker exec medkvadrat-lk-lan-nginx nginx -s reload
    echo "edge_reload 1"
  else
    echo "edge_nginx_t_failed 1"
    if [[ -f "${BACKUP}/fullchain.pem" ]]; then
      cp -a "${BACKUP}/fullchain.pem" "${BACKUP}/privkey.pem" "${CERT_DIR}/"
      echo "restored_prev 1"
    fi
    exit 7
  fi
else
  echo "edge_not_running 1"
fi
