#!/usr/bin/env bash
# Shared preflight for manual deploy.sh and GitHub Actions deploy workflow.
# Verifies the expected host CIFS mount is present and read-only before any
# container recreate. Does not remount, unmount, or create host paths.
# Output: fixed failure classes and safe flags only (no paths, options text, or env).

set -euo pipefail

TARGET="${LK_VDISK2_MOUNT:-/mnt/vdisk2}"

fail() {
  # class is a fixed token; flags are 0/1 only.
  echo "preflight_fail class=$1 cifs_ok=${2:-0} ro_ok=${3:-0}"
  exit 1
}

fstype="$(findmnt -n -o FSTYPE --target "$TARGET" 2>/dev/null || true)"
opts="$(findmnt -n -o OPTIONS --target "$TARGET" 2>/dev/null || true)"

if [ -z "$fstype" ]; then
  fail "vdisk_missing" 0 0
fi

cifs_ok=0
if [ "$fstype" = "cifs" ]; then
  cifs_ok=1
else
  fail "vdisk_not_cifs" 0 0
fi

ro_ok=0
if printf '%s' "$opts" | grep -Eq '(^|,)ro(,|$)'; then
  ro_ok=1
else
  fail "vdisk_not_ro" "$cifs_ok" 0
fi

echo "preflight_ok cifs_ok=1 ro_ok=1"
exit 0
