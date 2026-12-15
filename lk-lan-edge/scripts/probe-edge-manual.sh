#!/usr/bin/env bash
set -euo pipefail
EDGE="${LK_LAN_EDGE_ROOT:-/opt/medkvadrat/lk-lan-edge}"
cd "$EDGE"
OUT=$(mktemp)
trap 'rm -f "$OUT"' EXIT

classify() {
  local label="$1"
  python3 - "$OUT" "$label" <<'PY'
from pathlib import Path
import sys,re
t=Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
label=sys.argv[2]
print("===", label, "===")
print("out_lines", len(t.splitlines()))
low=t.lower()
print("ok_syntax", ("syntax is ok" in low) or ("test is successful" in low) or ("configuration file is valid" in low))
for pat,name in [
  ("emerg","emerg"),("cannot load certificate","cert_load"),
  ("permission denied","perm"),("no such file","enoent"),
  ("read-only","ro"),("failed","failed"),("broken pipe","broken_pipe"),
  ("oci","oci"),("unable to bind","bind"),("alert","alert"),
  ("error","error"),("unknown directive","unknown"),("bio_new_file","bio"),
  ("open()","open_call"),
]:
  if re.search(pat, t, re.I):
    print("hit", name)
for i,ln in enumerate([x for x in t.splitlines() if x.strip()][-8:],1):
  s=re.sub(r"/[^\s:]+", "<path>", ln)
  s=re.sub(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+", "<email>", s)
  print(f"safe_tail{i}", s[:180])
PY
}

echo "=== nginx -t plain ==="
docker run --rm --network host \
  -v "$EDGE/nginx.conf:/etc/nginx/nginx.conf:ro" \
  -v "$EDGE/certs:/certs:ro" \
  -v "$EDGE/logs:/var/log/nginx" \
  nginx:1.27-alpine nginx -t >"$OUT" 2>&1 || true
classify nginx_plain

echo "=== nginx -t hardened ==="
docker run --rm --network host --read-only \
  --tmpfs /tmp --tmpfs /var/cache/nginx --tmpfs /var/run \
  --cap-drop ALL --security-opt no-new-privileges:true \
  -v "$EDGE/nginx.conf:/etc/nginx/nginx.conf:ro" \
  -v "$EDGE/certs:/certs:ro" \
  -v "$EDGE/logs:/var/log/nginx" \
  nginx:1.27-alpine nginx -t >"$OUT" 2>&1 || true
classify nginx_hardened

echo "=== haproxy -c ==="
docker run --rm --network host \
  -v "$EDGE/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" \
  --cap-drop ALL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true \
  haproxy:2.9-alpine haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg >"$OUT" 2>&1 || true
classify haproxy_check

echo "=== logs dir ==="
ls -ld "$EDGE/logs" | awk '{print "logs_mode", $1, "uid", $3, "gid", $4}'

echo "=== nginx detached probe ==="
docker rm -f mk-edge-nginx-probe >/dev/null 2>&1 || true
docker run -d --name mk-edge-nginx-probe --network host \
  --read-only --tmpfs /tmp --tmpfs /var/cache/nginx --tmpfs /var/run \
  --cap-drop ALL --security-opt no-new-privileges:true \
  -v "$EDGE/nginx.conf:/etc/nginx/nginx.conf:ro" \
  -v "$EDGE/certs:/certs:ro" \
  -v "$EDGE/logs:/var/log/nginx" \
  nginx:1.27-alpine >/dev/null
sleep 2
docker inspect mk-edge-nginx-probe --format 'status={{.State.Status}} exit={{.State.ExitCode}} oom={{.State.OOMKilled}}'
docker logs mk-edge-nginx-probe >"$OUT" 2>&1 || true
classify nginx_detached
docker rm -f mk-edge-nginx-probe >/dev/null 2>&1 || true

echo "=== haproxy detached probe ==="
docker rm -f mk-edge-hap-probe >/dev/null 2>&1 || true
docker run -d --name mk-edge-hap-probe --network host \
  --cap-drop ALL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true \
  -v "$EDGE/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" \
  haproxy:2.9-alpine >/dev/null
sleep 2
docker inspect mk-edge-hap-probe --format 'status={{.State.Status}} exit={{.State.ExitCode}} oom={{.State.OOMKilled}}'
docker logs mk-edge-hap-probe >"$OUT" 2>&1 || true
classify haproxy_detached
docker rm -f mk-edge-hap-probe >/dev/null 2>&1 || true
