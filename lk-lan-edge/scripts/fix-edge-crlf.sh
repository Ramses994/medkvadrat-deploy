#!/usr/bin/env bash
# Strip CRLF from edge text configs/scripts; validate cert PEM shape; restart edge.
# Does not touch stack .env / DB_* / cert PEM bodies.
set -euo pipefail
EDGE_HOME="${HOME}/medkvadrat/lk-lan-edge"
EDGE_OPT="${LK_LAN_EDGE_ROOT:-/opt/medkvadrat/lk-lan-edge}"

strip_tree() {
  local d="$1"
  [[ -d "$d" ]] || return 0
  find "$d" -type f \( \
      -name '*.sh' -o -name '*.cfg' -o -name '*.conf' -o -name '*.yml' -o -name '*.md' -o -name '*.py' \
    \) -print0 | while IFS= read -r -d '' f; do
    # skip binary-ish
    if grep -q $'\r' "$f" 2>/dev/null; then
      sed -i 's/\r$//' "$f"
      echo "stripped $(basename "$f")"
    fi
  done
  find "$d/scripts" -type f -name '*.sh' -exec chmod +x {} \; 2>/dev/null || true
}

echo "=== strip home ==="
strip_tree "$EDGE_HOME"
echo "=== strip opt ==="
strip_tree "$EDGE_OPT"

echo "=== cert shape opt ==="
python3 - "${EDGE_OPT}/certs" <<'PY'
from pathlib import Path
import sys
d=Path(sys.argv[1])
for name in ("fullchain.pem","privkey.pem"):
  p=d/name
  if not p.exists():
    print(name, "missing"); continue
  b=p.read_bytes()
  text=b.decode("ascii", errors="replace")
  begin=sum(1 for ln in text.splitlines() if ln.startswith("-----BEGIN"))
  end=sum(1 for ln in text.splitlines() if ln.startswith("-----END"))
  cr=b.count(b"\r")
  print(name, "size", len(b), "begin", begin, "end", end, "cr", cr, "lines", text.count("\n")+1)
  # never print PEM body
PY

# Prefer /opt (install target with certs)
EDGE="$EDGE_OPT"
if [[ ! -f "$EDGE/certs/fullchain.pem" || ! -f "$EDGE/certs/privkey.pem" ]]; then
  echo "certs_missing_in_opt"
  exit 2
fi

# Ensure compose/configs have no CR left
python3 - "$EDGE" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
bad=[]
for p in root.rglob("*"):
  if not p.is_file():
    continue
  if p.suffix.lower() not in {".sh",".cfg",".conf",".yml",".md",".py"}:
    continue
  b=p.read_bytes()
  if b"\r" in b:
    bad.append(p.name)
print("crlf_remaining", len(bad))
if bad:
  print("crlf_names", ",".join(bad[:20]))
  raise SystemExit(3)
print("crlf_clean 1")
PY

cd "$EDGE"
echo "=== recreate edge ==="
docker compose -f docker-compose.yml up -d --force-recreate
sleep 3
docker ps -a --format '{{.Names}} {{.Status}}' | awk '/lk-lan/'
ss -lnt | awk '
  $4=="192.168.2.104:443"{print "lan443"}
  $4=="127.0.0.1:10443"{print "loop10443"}
  $4=="127.0.0.1:7443"{print "loop7443"}
'

# If still restarting, capture classified logs
for c in medkvadrat-lk-lan-nginx medkvadrat-lk-lan-haproxy; do
  st=$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo missing)
  echo "status ${c} ${st}"
  if [[ "$st" != "running" ]]; then
    docker logs "$c" --tail 20 2>&1 | python3 - <<'PY'
import sys,re
t=sys.stdin.read()
print("fail_lines", len(t.splitlines()))
for pat,name in [
  (r"broken pipe","broken_pipe"),
  (r"emerg","emerg"),
  (r"cannot load certificate","cert_load"),
  (r"Permission denied","perm"),
  (r"Read-only","ro_fs"),
  (r"Address already in use","busy"),
  (r"invalid","invalid"),
  (r"unknown directive","unknown_dir"),
]:
  if re.search(pat,t,re.I): print("hit", name)
if t.strip():
  # last line length + whether looks like config parse
  last=[ln for ln in t.splitlines() if ln.strip()][-1]
  print("last_len", len(last))
PY
  fi
done
