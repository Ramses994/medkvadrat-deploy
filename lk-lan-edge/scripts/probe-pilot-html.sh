#!/usr/bin/env bash
set -euo pipefail
bash /tmp/check-env-invariants.sh
code=$(curl -sS -o /tmp/pilot.bin -D /tmp/pilot.hdr -w '%{http_code}' -H 'Accept: text/html' http://192.168.2.104:8082/dashboard/pilot-lk || true)
loc=$(awk 'tolower($1)=="location:"{print $2; exit}' /tmp/pilot.hdr | tr -d '\r')
echo "pilot_html_http ${code}"
echo "pilot_html_redir ${loc:-none}"
rm -f /tmp/pilot.bin /tmp/pilot.hdr
