#!/usr/bin/env python3
"""Validate fullchain+privkey without printing subjects/SANs/paths."""
from __future__ import annotations

import datetime as dt
import subprocess
import sys
from pathlib import Path


def _run(cmd: list[str]) -> str:
    return subprocess.check_output(cmd, text=True)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage_error")
        return 2
    stage = Path(sys.argv[1])
    full = stage / "fullchain.pem"
    key = stage / "privkey.pem"
    if not full.is_file() or not key.is_file():
        print("files_missing")
        return 4
    if full.stat().st_size < 100 or key.stat().st_size < 100:
        print("files_too_small")
        return 4

    # Compare public keys (works for RSA and ECDSA).
    cert_pub = _run(["openssl", "x509", "-in", str(full), "-pubkey", "-noout"])
    key_pub = _run(["openssl", "pkey", "-in", str(key), "-pubout"])
    if cert_pub.strip() != key_pub.strip():
        print("pubkey_mismatch")
        return 5
    print("pubkey_match 1")

    end = _run(["openssl", "x509", "-noout", "-enddate", "-in", str(full)])
    raw = end.strip().split("=", 1)[1]
    exp = dt.datetime.strptime(raw, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=dt.timezone.utc)
    days = (exp - dt.datetime.now(dt.timezone.utc)).days
    print("days_left", days)
    if days < 3:
        print("cert_expiring_soon 1")
        return 6
    print("cert_ok 1")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
