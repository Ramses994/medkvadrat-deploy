# LAN HTTPS edge (`lk.medkvadrat.ru` → patient-web `:8083`)

Terminates TLS on `srv-zab` for clinic LAN clients after AD split-DNS, without sending
office traffic to the public VPS or the clinic edge router hairpin path.

## Layout

| Listener | Role |
|---|---|
| `192.168.2.104:443` (stream SNI) | `lk.medkvadrat.ru` → local TLS terminator; other SNI → `cc-files` on loopback |
| `127.0.0.1:10443` (TLS) | Cabinet cert + reverse proxy **only** to `http://127.0.0.1:8083` |
| `127.0.0.1:7443` | `cc-files-proxy` after rebind (was LAN `:443`) |

Does **not** publish `medkvadrat-patient-api` (`:8082`). Does **not** change stack `.env`
(`DB_*`, `REMINDER_ENABLED`, `LK_COOKIE_SECURE`).

Security headers `Cache-Control` / `X-Frame-Options` / `X-Content-Type-Options` stay on
patient-web. This edge adds **HSTS** only.

## Activate (srv-zab)

1. Rebind cc-files: `sudo bash scripts/rebind-cc-files-443.sh`
2. Install certs into `certs/fullchain.pem` + `certs/privkey.pem` via
   `scripts/sync-certs-from-vps.sh user@<vps-tailscale-ip>` (needs `~/.ssh/lk_vps_deploy`)
   or VPS certbot deploy hook (`scripts/vps-certbot-deploy-hook.sh`).
3. Start edge: `sudo bash scripts/start-edge.sh`
4. AD DNS (domain controller): see `../docs/lk/lan-split-dns.md`

## OTP rate limit / X-Forwarded-For

Edge sets `X-Forwarded-For` to the real client and `X-Forwarded-Proto: https`.
patient-web must append with `$proxy_add_x_forwarded_for` (not replace with `$remote_addr`)
so the API keeps the **first** hop as the client IP.
