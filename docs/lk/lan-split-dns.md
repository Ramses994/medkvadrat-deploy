# AD DNS: split-horizon for the patient cabinet (Variant C)

Perform on the **Active Directory DNS** console (domain controller). Do not change public DNS
(the VPS must keep serving Internet clients).

## Goal

LAN clients resolve the cabinet name to the stand LAN address only (no RFC1918 `172.19/12`
extra A record, no public VPS A record inside AD).

## Record parameters

| Field | Value |
|---|---|
| Zone | zone that hosts the cabinet name (same zone where the public hostname’s left label lives) |
| Name (relative) | `lk` |
| Type | `A` |
| TTL | `300` (or zone default ≤ 300 while rolling out) |
| IPv4 | `192.168.2.104` |
| FQDN result | `lk` + zone apex → cabinet FQDN used in the browser |

## Steps

1. Open **DNS Manager** → Forward Lookup Zones → select the zone for the cabinet domain.
2. Find existing `lk` records:
   - Delete any **A** pointing into `172.19.0.0/12`.
   - Delete any **A** pointing at the public VPS address (Internet clients keep using public DNS).
   - Delete stale **CNAME** for `lk` if present.
3. Create / edit **A** `lk` → `192.168.2.104`.
4. On a LAN client: `ipconfig /flushdns` (Windows) or restart the stub resolver.

## Verification commands (LAN workstation)

```bat
nslookup lk.medkvadrat.ru
```

Expect **exactly one** IPv4 answer: `192.168.2.104` (no `172.19.*`, no public VPS A).

```bat
nslookup lk.medkvadrat.ru 1.1.1.1
```

Public resolver may still return the VPS A (expected; AD split-horizon only).

PowerShell TLS check against the stand (no browser cache):

```powershell
$tcp = New-Object Net.Sockets.TcpClient
$tcp.Connect('192.168.2.104', 443)
# Then open https://lk.medkvadrat.ru/ in the browser after DNS flush.
```

## Rollback

Restore the previous AD `A`/`CNAME` from DNS scavenger history or your change log.
Keep `http://192.168.2.104:8083` as emergency HTTP access (browser will warn).
