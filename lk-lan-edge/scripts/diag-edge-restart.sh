#!/usr/bin/env bash
# Safe edge restart diagnostics — classes/counts only, no cert/body dumps.
set -euo pipefail
EDGE_HOME="${HOME}/medkvadrat/lk-lan-edge"
EDGE_OPT="${LK_LAN_EDGE_ROOT:-/opt/medkvadrat/lk-lan-edge}"

echo "=== ctr ==="
docker ps -a --format '{{.Names}} {{.Status}}' | awk '/lk-lan|staff-dash|api-gateway|patient-web|cc-files-proxy|zabbix-web/'

echo "=== listeners ==="
ss -lnt | awk '
  $4=="192.168.2.104:443"{print "lan443"}
  $4=="127.0.0.1:7443"{print "loop7443"}
  $4=="127.0.0.1:10443"{print "loop10443"}
  $4=="127.0.0.1:8082"{print "loop8082"}
  $4=="192.168.2.104:8082"{print "lan8082"}
  $4 ~ /:8083$/{print "web8083"}
  $4 ~ /:80$/{print "http80"}
'

classify_dir() {
  local d="$1" label="$2"
  echo "=== tree ${label} ==="
  if [[ ! -d "$d" ]]; then echo "missing"; return; fi
  echo "exists 1"
  # CRLF in text configs/scripts
  local crlf=0
  while IFS= read -r -d '' f; do
    if grep -q $'\r' "$f" 2>/dev/null; then crlf=$((crlf+1)); fi
  done < <(find "$d" -maxdepth 2 -type f \( -name '*.sh' -o -name '*.cfg' -o -name '*.conf' -o -name '*.yml' \) -print0 2>/dev/null)
  echo "crlf_files ${crlf}"
  # cert presence/modes only
  if [[ -d "$d/certs" ]]; then
    echo "certs_dir 1"
    for n in fullchain.pem privkey.pem; do
      if [[ -e "$d/certs/$n" ]]; then
        python3 - "$d/certs/$n" <<'PY'
import os,sys,stat
p=sys.argv[1]
st=os.stat(p)
mode=stat.filemode(st.st_mode)
print("cert", os.path.basename(p), "mode", mode, "size", st.st_size, "uid", st.st_uid, "gid", st.st_gid)
# symlink?
print("cert", os.path.basename(p), "islink", os.path.islink(p))
if os.path.islink(p):
  t=os.readlink(p)
  # only say whether target looks absolute/relative, not the path text
  print("cert", os.path.basename(p), "link_abs", t.startswith("/"), "link_len", len(t))
PY
      else
        echo "cert ${n} missing"
      fi
    done
  else
    echo "certs_dir 0"
  fi
  for f in haproxy.cfg nginx.conf docker-compose.yml; do
    if [[ -f "$d/$f" ]]; then
      python3 - "$d/$f" <<'PY'
import sys
from pathlib import Path
b=Path(sys.argv[1]).read_bytes()
print(Path(sys.argv[1]).name, "bytes", len(b), "crlf", b.count(b"\r"), "lf", b.count(b"\n"))
PY
    else
      echo "${f} missing"
    fi
  done
}

classify_dir "$EDGE_HOME" home
classify_dir "$EDGE_OPT" opt

echo "=== inspect nginx ==="
docker inspect medkvadrat-lk-lan-nginx --format 'status={{.State.Status}} oom={{.State.OOMKilled}} exit={{.State.ExitCode}} err={{.State.Error}} restarting={{.State.Restarting}}' 2>/dev/null || echo missing
docker inspect medkvadrat-lk-lan-nginx --format 'ro={{.HostConfig.ReadonlyRootfs}} caps={{json .HostConfig.CapAdd}} capdrop={{json .HostConfig.CapDrop}}' 2>/dev/null || true
docker inspect medkvadrat-lk-lan-nginx --format '{{range .Mounts}}{{.Destination}} {{.Mode}} {{.RW}}|{{end}}' 2>/dev/null || true

echo "=== inspect haproxy ==="
docker inspect medkvadrat-lk-lan-haproxy --format 'status={{.State.Status}} oom={{.State.OOMKilled}} exit={{.State.ExitCode}} err={{.State.Error}} restarting={{.State.Restarting}}' 2>/dev/null || echo missing

echo "=== logs class ==="
for c in medkvadrat-lk-lan-nginx medkvadrat-lk-lan-haproxy; do
  echo "-- ${c} --"
  docker logs "$c" --tail 40 2>&1 | python3 - <<'PY'
import sys,re
t=sys.stdin.read()
print("lines", len(t.splitlines()))
# classify without dumping raw
classes=[]
for pat,name in [
  (r"broken pipe", "broken_pipe"),
  (r"OCI runtime", "oci_runtime"),
  (r"permission denied", "perm_denied"),
  (r"emerg", "nginx_emerg"),
  (r"cannot load certificate", "cert_load"),
  (r"SSL", "ssl_token"),
  (r"Read-only file system", "ro_fs"),
  (r"no such file", "enoent"),
  (r"Address already in use", "addr_in_use"),
  (r"invalid", "invalid"),
  (r"CRLF|\r", "cr_hint"),
  (r"executable file not found", "exec_missing"),
  (r"cap_", "cap"),
]:
  if re.search(pat, t, re.I):
    classes.append(name)
print("classes", ",".join(classes) or "none")
# exit-ish last non-empty line length only
lines=[ln for ln in t.splitlines() if ln.strip()]
if lines:
  last=lines[-1]
  print("last_len", len(last))
  print("last_has_broken_pipe", "broken pipe" in last.lower())
  print("last_has_oci", "OCI" in last)
PY
done

echo "=== journal class ==="
journalctl -u docker.service -u containerd.service --since "2 hours ago" --no-pager 2>/dev/null | python3 - <<'PY'
import sys,re
t=sys.stdin.read()
print("j_lines", len(t.splitlines()))
for pat,name in [
  (r"broken pipe", "broken_pipe"),
  (r"OCI runtime", "oci_runtime"),
  (r"medkvadrat-lk-lan", "edge_name"),
  (r"permission denied", "perm"),
  (r"apparmor", "apparmor"),
  (r"seccomp", "seccomp"),
]:
  print("j_"+name, len(re.findall(pat, t, re.I)))
PY
