# Variant C — operator activation (srv-zab)

Hard invariants: do not change `DB_*`, `.228`, `REMINDER_ENABLED`, `LK_COOKIE_SECURE`,
or remove the public HTTPS origin from `LK_WEB_ORIGINS`. Edge proxies only to web `:8083`.
API stays on loopback `:8082`. Do not touch host `:80` (Zabbix).

## 1) VPS: authorize stand deploy key

On **srv-zab**:

```bash
ls -l ~/.ssh/lk_vps_deploy ~/.ssh/lk_vps_deploy.pub
# copy pubkey to clipboard / ticket (do not paste private key anywhere)
cat ~/.ssh/lk_vps_deploy.pub
```

On **VPS** (console or existing admin SSH), as the user that can read LE live material
(usually `root`):

```bash
umask 077
mkdir -p ~/.ssh
chmod 700 ~/.ssh
# append the single pubkey line from srv-zab:
echo 'ssh-ed25519 AAAA... lk-lan-edge-cert-sync' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

Probe from **srv-zab** (replace `USER` and `TS_IP`):

```bash
ssh -i ~/.ssh/lk_vps_deploy -o IdentitiesOnly=yes -o BatchMode=yes \
  USER@TS_IP 'test -r /etc/letsencrypt/live/lk.medkvadrat.ru/fullchain.pem && echo certs_readable'
```

Expect `certs_readable`. If denied, use a principal that can read the LE live directory.

## 2) AD DNS (domain controller)

In the forward-lookup zone for the cabinet domain:

1. Delete `lk` **A** records in `172.19.0.0/12`.
2. Delete `lk` **A** records pointing at the public VPS (keep public DNS unchanged).
3. Create/set **A** `lk` → `192.168.2.104`, TTL ≤ 300 during rollout.

LAN checks (workstation):

```bat
ipconfig /flushdns
nslookup lk.medkvadrat.ru
```

Expect **exactly one** IPv4: `192.168.2.104`.

Public resolver may still return the VPS A (expected split-horizon).

## 3) Free :443, install edge, sync certs, start

On **srv-zab** (interactive sudo password once for step A):

```bash
# A) sudo once: copy edge tree to /opt + rebind cc-files to loopback :7443
cd ~/medkvadrat/lk-lan-edge
bash scripts/install-on-stand.sh

# B) pull LE material (needs step 1 success)
cd /opt/medkvadrat/lk-lan-edge
bash scripts/sync-certs-from-vps.sh USER@TS_IP

# C) start HAProxy SNI + TLS nginx → :8083; also refreshes staff-dash :8082
bash scripts/start-edge.sh
bash scripts/verify-edge.sh
```

`install-on-stand.sh` rebinds `cc-files-proxy` to `127.0.0.1:7443`, keeps API on
`127.0.0.1:8082`, and ensures staff-dash LAN front on `192.168.2.104:8082`
(`/dashboard*` only).

## 4) Functional checks (`patient_id=1587578`)

From a LAN client (after DNS flush):

1. Open the cabinet over HTTPS (SNI name). Login via OTP (pilot).
2. Confirm profile `patient_id` matches control id (select candidate if asked).
3. History: services with payment status; money UI uses 2 fraction digits; empty lists hidden.
4. Studies: PDF canvas only (`no-store`, inline without filename, no download, contextmenu blocked, Escape returns focus). Without disk roots: controlled unavailable class.
5. Logs: no phones/codes/emails/paths/filenames/URLs/raw errors; Origin values not logged.

Port expectations after start:

| Listener | Expected owner |
|---|---|
| `192.168.2.104:443` | edge HAProxy |
| `127.0.0.1:10443` | edge nginx TLS |
| `127.0.0.1:7443` | cc-files-proxy |
| `127.0.0.1:8082` | api-gateway |
| `0.0.0.0:8083` | patient-web |
| `0.0.0.0:80` | Zabbix (unchanged) |
