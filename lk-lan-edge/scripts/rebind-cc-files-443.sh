#!/usr/bin/env bash
# Move cc-files-proxy host publish from stand LAN :443 to loopback :7443
# so lk-lan-edge can own 192.168.2.104:443 with SNI routing.
# Idempotent. Does not touch medkvadrat .env / DB / REMINDER_ENABLED.
set -euo pipefail

COMPOSE_DIR="$(docker inspect cc-files-proxy-1 --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}')"
if [[ -z "${COMPOSE_DIR}" || ! -d "${COMPOSE_DIR}" ]]; then
  echo "cc_files_compose_missing"
  exit 1
fi

FILE="${COMPOSE_DIR}/docker-compose.yml"
BACKUP="${FILE}.bak-lk-lan-edge"
if [[ ! -f "${BACKUP}" ]]; then
  cp -a "${FILE}" "${BACKUP}"
  echo "backup_created 1"
else
  echo "backup_exists 1"
fi

python3 - "${FILE}" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
# Match any host IP publish of :443 -> container :443 (quoted or bare).
new, n = re.subn(
    r"(['\"]?)(?:\d{1,3}(?:\.\d{1,3}){3}):443:443(/tcp)?(['\"]?)",
    r"\g<1>127.0.0.1:7443:443\g<2>\g<3>",
    text,
)
if n == 0:
    if "127.0.0.1:7443:443" in text:
        print("already_rebound 1")
    else:
        print("pattern_not_found 1")
        raise SystemExit(2)
else:
    path.write_text(new, encoding="utf-8")
    print("rebound_replacements", n)

text = path.read_text(encoding="utf-8")
print("has_loopback_7443", "127.0.0.1:7443:443" in text)
print("has_stand_443_publish", "192.168.2.104:443:443" in text)
PY

cd "${COMPOSE_DIR}"
docker compose up -d --force-recreate proxy
echo "cc_files_recreate_done 1"
ss -lnt | awk '/:443|:7443/ {print "listen", $4}'
