#!/usr/bin/env bash
# Start / recreate medkvadrat-lk-lan-edge after certs are in place and cc-files rebound.
set -euo pipefail
EDGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "${EDGE_DIR}"

if [[ ! -f certs/fullchain.pem || ! -f certs/privkey.pem ]]; then
  echo "certs_missing"
  exit 2
fi

# Quick modulus check
python3 - <<'PY'
import subprocess
from pathlib import Path
full = Path("certs/fullchain.pem")
key = Path("certs/privkey.pem")
pub = subprocess.check_output(["openssl", "x509", "-noout", "-modulus", "-in", str(full)], text=True)
priv = subprocess.check_output(["openssl", "rsa", "-noout", "-modulus", "-in", str(key)], text=True)
assert pub.strip() == priv.strip()
print("modulus_match 1")
PY

mkdir -p logs
docker compose -f docker-compose.yml up -d --force-recreate
docker exec medkvadrat-lk-lan-nginx nginx -t
docker exec medkvadrat-lk-lan-haproxy haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg
echo "edge_up 1"
ss -lnt | awk '/192.168.2.104:443|:10443|:7443/ {print "listen", $4}'
