# Changelog

## 2.2.1 (2026-12-13)

- Free WiFi fix: guests could lose DNS ("no internet") after the hotspot restarted, because its own allow rules ended up below the guest firewall. The guest firewall now allows the hotspot DNS port (UDP/TCP 64872) itself

## 2.2.0 (2026-12-07)

- Free WiFi: daily data caps for all guests together, one per link: `FZPoolMB` (Starlink, default 0 = no cap) and `FZBackupPoolMB` (MTN, default 1024 MB)
  - MTN cap used up: guests pause while on MTN; Starlink cap used up: new state `full` until `FZResetTime`
  - Usage shown in `FZ-Status`, kept across reboots, reset by `FZ-Reset`
- `fz-install.rsc` adds new settings to an existing FreeWiFi-Settings and keeps your values

## 2.1.0 (2026-12-06)

- New optional free WiFi (freemium) add-on: `fz-install.rsc` / `fz-remove.rsc`
  - Guest WiFi on its own bridge and subnet, Hotspot with users per MAC address
  - Daily allowance per device (time, data, speed) plus a total cap for all guests, renewed at `FZResetTime`
  - `auto` (MAC login, page only at a limit) or `click` ("Connect free") login
  - Opening hours, on/off (`FZ-Toggle`), status (`FZ-Status`)
  - Backup policy `never` / `short` / `always` with `FZGraceSec` and separate backup limits
  - Guest VPN `off` / `shield` / `lan` / `own`
  - Guests limited to DHCP, DNS and the login page; LAN, private ranges, guest-to-guest traffic, MAC Winbox and neighbour discovery blocked
- `FO-Apply`: the free WiFi hotspot no longer counts as a LAN captive portal for the shield rule
- Build: long lines in the installers are wrapped
- Free WiFi: the hotspot's own catch-all queue is switched off (`install-hotspot-queue=no`), so per-device and total speed limits apply
- Free WiFi: guest queues use fq-codel (queue type `FZ-fq`) for low delay when a guest fills their limit

## 2.0.0 (2026-11-14)

- Sub-second failover: Netwatch ICMP burst probe disables the primary route directly
- Configurable switch-back hold (`FOHoldSec`)
- All settings in one script (`Starlink-Settings`), applied by `FO-Apply`
- Multiple WireGuard profiles (`WG-Profiles`), switch with `WG-Apply`
- `WG-Import` saves the router's live WireGuard config as a profile
- Configurable WAN ports (`FO-Ports`); retired WAN ports return to the LAN bridge
- Primary restored immediately if the backup link drops
- VPN pause survives reboots
- Hotspot detected automatically for the VPN shield rule
- MSS clamp limited to tunnel traffic
- `FO-Status` summary script
- `fo-cleanup-v1.rsc` removes the v1 setup

## 1.0.0

- Manual setup: 2-second ping monitor, polling "Brain" scheduler, VPN shield after repeated drops
