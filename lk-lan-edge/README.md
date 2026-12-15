# LAN HTTPS edge (`lk.medkvadrat.ru` → patient-web `:8083`)

Terminates TLS on `srv-zab` for clinic LAN clients after AD split-DNS, without sending
office traffic through the public VPS hairpin path.

## Layout

| Component | Listener | Role |
|---|---|---|
| HAProxy | `192.168.2.104:443` | SNI: cabinet → TLS terminator (PROXY proto); other → `cc-files` |
| nginx | `127.0.0.1:10443` | LE cert + reverse proxy **only** to `http://127.0.0.1:8083` + HSTS |
| cc-files | `127.0.0.1:7443` | rebound from LAN `:443` |

Does **not** publish API (`:8082` is loopback-only in compose). Staff UI for LAN is
`staff-dash-proxy` on `192.168.2.104:8082` **only** for `/dashboard*` — declared in
the **main** `docker-compose.yml` so `deploy.sh` / Actions `docker compose up -d`
keep it alive. Dashboard CIDR default includes `172.16.0.0/12` (docker-proxy peer);
nginx keeps `allow 192.168.0.0/16`. Manual helper: `bash scripts/start-staff-dash-proxy.sh`.
Does **not** change `DB_*` / `REMINDER_ENABLED` / `LK_COOKIE_SECURE`.

Edge compose notes: keep configs LF (see `.gitattributes`); HAProxy runs as root
(`user: "0:0"`) so host `:443` can bind; do not `cap_drop: ALL` on nginx (needs
DAC to read stand-owned LE material). `start-edge.sh` strips CRLF before up.

Does **not** duplicate patient-web `Cache-Control` / `X-Frame-Options` / `X-Content-Type-Options`.

## Activate

Full operator runbook: `../docs/lk/lan-edge-activation.md` (VPS key, AD DNS, sudo rebind, sync, start, verify).

```bash
# on srv-zab — sudo once for cc-files rebind
bash scripts/install-on-stand.sh
# after pubkey is on VPS and AD DNS is updated:
cd /opt/medkvadrat/lk-lan-edge
bash scripts/sync-certs-from-vps.sh user@<vps-tailscale-ipv4>
bash scripts/start-edge.sh
bash scripts/verify-edge.sh
```

AD DNS record sheet: `../docs/lk/lan-split-dns.md`

## X-Forwarded-For

HAProxy sends PROXY v2 to nginx → `$remote_addr` is the real client →
`X-Forwarded-For: <client>` → patient-web appends with `$proxy_add_x_forwarded_for` →
API `normalizeIP` takes the **first** hop (per-client OTP IP limit, no glue to 127.0.0.1).
