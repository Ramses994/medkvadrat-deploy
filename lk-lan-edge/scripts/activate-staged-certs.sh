#!/usr/bin/env bash
# Promote certs.staging-push → certs with validation (used by VPS deploy hook).
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
STAGE_PUSH="${EDGE_DIR}/certs.staging-push"
CERT_DIR="${EDGE_DIR}/certs"
BACKUP="${EDGE_DIR}/certs.prev"

if [[ ! -f "${STAGE_PUSH}/fullchain.pem" || ! -f "${STAGE_PUSH}/privkey.pem" ]]; then
  echo "staged_missing"
  exit 2
fi

python3 - "${STAGE_PUSH}" <<'PY'
import sys, subprocess
from pathlib import Path
stage = Path(sys.argv[1])
full, key = stage / "fullchain.pem", stage / "privkey.pem"
pub = subprocess.check_output(["openssl", "x509", "-noout", "-modulus", "-in", str(full)], text=True)
priv = subprocess.check_output(["openssl", "rsa", "-noout", "-modulus", "-in", str(key)], text=True)
assert pub.strip() == priv.strip(), "modulus_mismatch"
print("modulus_match 1")
PY

mkdir -p "${CERT_DIR}" "${BACKUP}"
if [[ -f "${CERT_DIR}/fullchain.pem" ]]; then
  cp -a "${CERT_DIR}/fullchain.pem" "${CERT_DIR}/privkey.pem" "${BACKUP}/"
fi
install -m 640 "${STAGE_PUSH}/fullchain.pem" "${CERT_DIR}/fullchain.pem"
install -m 600 "${STAGE_PUSH}/privkey.pem" "${CERT_DIR}/privkey.pem"
rm -f "${STAGE_PUSH}/fullchain.pem" "${STAGE_PUSH}/privkey.pem"

if docker inspect medkvadrat-lk-lan-nginx >/dev/null 2>&1; then
  docker exec medkvadrat-lk-lan-nginx nginx -t
  docker exec medkvadrat-lk-lan-nginx nginx -s reload
  echo "edge_reload 1"
fi
echo "activated 1"
