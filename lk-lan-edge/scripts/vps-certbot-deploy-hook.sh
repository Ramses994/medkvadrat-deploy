#!/usr/bin/env bash
# Install on the public VPS as a certbot deploy hook (example):
#   /etc/letsencrypt/renewal-hooks/deploy/push-lk-certs-to-stand.sh
# Pushes renewed material to srv-zab over Tailscale SSH.
set -euo pipefail

STAND_SSH="${LK_STAND_SSH:-administrator@100.110.244.37}"
SSH_KEY="${LK_STAND_SSH_KEY:-/root/.ssh/lk_stand_deploy}"
REMOTE_DIR="${LK_STAND_CERT_DIR:-/opt/medkvadrat/lk-lan-edge/certs.staging-push}"
LIVE="${RENEWED_LINEAGE:-/etc/letsencrypt/live/lk.medkvadrat.ru}"

scp -i "${SSH_KEY}" -o IdentitiesOnly=yes -o BatchMode=yes \
  "${LIVE}/fullchain.pem" "${LIVE}/privkey.pem" \
  "${STAND_SSH}:${REMOTE_DIR}/"

ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o BatchMode=yes "${STAND_SSH}" \
  "sudo /opt/medkvadrat/lk-lan-edge/scripts/activate-staged-certs.sh"
