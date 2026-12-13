# MIKROTIK DUAL-WAN FAILOVER, VPN SHIELD & VOUCHER SYSTEM MANUAL (v2)

**Architecture:** Sub-second Starlink → MTN failover + configurable switch-back + VPN Shield with switchable WireGuard profiles + Captive Portal
**Written for:** RouterOS 7.24.x on a hAP ac² (works on any RouterOS 7.24+ router)
**Files:** `fo-cleanup-v1.rsc` (removes the v1 setup) · `fo-install-v2.rsc` (installs v2) · `fo-wg-import.rsc` (saves your live VPN as a profile) · `fz-install.rsc` / `fz-remove.rsc` (optional free WiFi add-on, [section 12](#12-free-wifi-freemium-add-on))

---

## What changed from v1

| | v1 | v2 |
| --- | --- | --- |
| Detection | 1 ping every 2s, Brain polls every 2s (≈2–4s to switch) | 5-ping burst every second; Netwatch pulls the route itself (typically under 1s) |
| Switch back | Fixed 4s | `FOHoldSec` seconds (default 2) |
| Settings | Hard-coded in many commands | One script: **Starlink-Settings** |
| WireGuard | One server, edit by hand | Any number of profiles in **WG-Profiles**, switch with one line |
| Ports | ether1 / ether2 fixed | Any two ports, set in settings, applied by **FO-Ports** |
| MTN cable unplugged while on backup | Traffic stayed off Starlink | Starlink route restored right away |
| VPN pause | Lost on reboot | Survives reboot (pause = tunnel interface disabled) |
| Shield with no Hotspot | `hotspot=auth` blocked it | Hotspot is detected automatically |
| MSS clamp | All traffic | Tunnel traffic only (direct traffic keeps full speed) |
| Install | Many paste blocks | Two files, two commands |

Every object v2 creates is named or commented `FO-…`, so it is easy to find and remove.

---

## 1. Network Topology

```text
                          +------------------------+
                          |  Starlink Mini (WAN1)  |  Primary
                          |  FOStarlinkPort        |  (default ether1)
                          +-----------+------------+
                                      |
+---------------------+   +-----------v------------+   +-----------------------+
|  Local LAN / WiFi   <---+    MikroTik hAP ac²    +--->  MTN 4G Router (WAN2) |  Backup
|  (192.168.88.0/24)  |   |    (Routing Engine)    |   |  FOMTNPort            |
+---------------------+   +-----------+------------+   |  (default ether2)     |
                                      | WireGuard       +-----------------------+
                          +-----------v------------+
                          |  Commercial VPN        |  Static public IP
                          |  (active WG profile)   |  ("session shield")
                          +------------------------+
```

---

## 2. How the failover works

```text
 Netwatch "FO-Probe" ── bursts of 5 pings, 100ms apart, every 1s, to 9.9.9.9
       │                (9.9.9.9 can ONLY go through Starlink; a blackhole
       │                 route drops it otherwise, so it can't "escape" via MTN)
       │
       ├─ burst fails (≥50% loss or avg > 300ms) ──► disables FO-Starlink-Main
       │                                             instantly (if MTN link is up)
       │                                             → traffic flows over MTN
       ▼
 FO-Brain (every 1s)
   • counts drops; after FOFlapLimit drops in FOFlapWindow → VPN shield ON (auto mode)
   • Starlink healthy for FOHoldSec checks in a row → FO-Starlink-Main back ON
   • MTN cable/link gone while on backup → Starlink route back ON immediately
 FO-Cooldown (every FOFlapWindow)
   • quiet window → shield OFF (auto mode), drop counter reset
```

**Why the VPN shield matters more now:** each switch changes your public IP, which drops calls and downloads. With a sub-second trigger, switches happen more often, and Starlink has frequent short dropouts. With the shield on, your apps only ever see the VPN's IP, so a switch is just a short pause. If you mostly care about calls, set `FOShieldMode` to `"always"`.

---

## 3. Install / Upgrade

> ⚠️ Do this on **WiFi** (or a LAN port that is not one of the two WAN ports). Internet will drop for a few seconds while the WAN ports are rebuilt.

### Step 1: Back up the current config

In **Terminal**:

```routeros
/system backup save name=pre-fo-v2
/export file=pre-fo-v2
```

### Step 2: Upload the two files

WebFig (`192.168.88.1`) → **Files** → **Upload**, and choose `fo-cleanup-v1.rsc` and `fo-install-v2.rsc`.

### Step 3: Remove v1, install v2

In **Terminal**:

```routeros
/import file-name=fo-cleanup-v1.rsc
/import file-name=fo-install-v2.rsc
```

- If you never used the v1 manual, skip the cleanup line.
- If something fails, run it again with `verbose=yes` at the end to see which line stopped it.

What the installer does:

1. Locks the bridge MAC (one time).
2. Installs the program scripts (`FO-Apply`, `FO-Ports`, `FO-Brain`, `FO-Cooldown`, `FO-Boot`, `FO-Status`, `FO-VPN-Toggle`, `WG-Apply`, `WG-Import`).
3. Creates **Starlink-Settings** with the defaults (ether1 = Starlink, ether2 = MTN). An older non-v2 `Starlink-Settings` is renamed to `Starlink-Settings-old` rather than deleted, so copy any custom values across.
4. Creates **WG-Profiles** and imports your current VPN as a profile named `current`.
5. Runs `FO-Apply` and `FO-Boot`.

Re-importing the installer later (for an update) replaces the program scripts but **keeps** your Starlink-Settings and WG-Profiles.

### Step 4: Check it

```routeros
/system script run FO-Status
```

You should see `Internet via: Starlink` and `Starlink probe: up` (the probe waits about 30s after a reboot before it starts).

### Step 5: Check your imported VPN profile

**System → Scripts → WG-Profiles** should contain a `current` line with one IPv4 `/32` address.

- **No `current` line, or the wrong address:** run the WireGuard import (section 6.1). It reads what's live on the router and picks the newest tunnel address, which is the right one in most v1 setups.
- **Address correct:** run `WG-Apply` once to remove any stale extra addresses from the tunnel:

```routeros
/system script run WG-Apply
```

**Fresh router (no existing VPN):** add a profile as in section 6, then run `WG-Apply`. Until then the shield has no tunnel to use, so leave `FOShieldMode` on `"auto"` or `"off"`.

---

## 4. Settings (Starlink-Settings)

**To change a setting:** **System → Scripts** → open **Starlink-Settings** → edit the value → **OK** → run **FO-Apply**.

| Setting | Default | What it does |
| --- | --- | --- |
| `FOStarlinkPort` | `"ether1"` | Port the Starlink Mini is on |
| `FOMTNPort` | `"ether2"` | Port the MTN router is on |
| `FOLANBridge` | `"bridge"` | LAN bridge; a port that stops being WAN is returned here |
| `FOLANSubnet` | `"192.168.88.0/24"` | LAN subnet, never sent into the VPN |
| `FOMonitorHost` | `"9.9.9.9"` | Host pinged only through Starlink. **Never use it as DNS** |
| `FOProbeInterval` | `"1s"` | How often a burst starts |
| `FOProbeCount` | `5` | Pings per burst |
| `FOProbeSpacing` | `"100ms"` | Gap between pings |
| `FOProbeTimeout` | `"500ms"` | Wait per reply |
| `FOProbeLoss` | `50` | Loss % that fails a burst (lower = more sensitive) |
| `FOProbeMaxAvg` | `"300ms"` | Average ping that fails a burst (the RouterOS default of 100ms is too strict for Starlink) |
| `FOHoldSec` | `2` | Seconds Starlink must stay healthy before switching back |
| `FOMTNDistance` | `2` | MTN backup route distance (must be above 1) |
| `FOShieldMode` | `"auto"` | `"auto"`, `"always"` or `"off"` (see section 2) |
| `FOFlapLimit` | `2` | Drops in one window that turn the auto shield on |
| `FOFlapWindow` | `"10m"` | Length of the drop-counting window |
| `FOWGIf` | `"wg-commercial"` | WireGuard interface used by the shield |
| `FOMSS` | `1240` | TCP MSS inside the tunnel (MTU − 40) |
| `FOHotspot` | `"auto"` | `"auto"` detects a Hotspot server; or `"yes"` / `"no"` |
| `FODNS` | `"8.8.8.8,1.1.1.1"` | Router DNS servers |

**Tuning tips**

- **Switches too often on tiny blips:** raise `FOProbeLoss` to `70`, or `FOProbeMaxAvg` to `"500ms"`.
- **Bounces back to Starlink too soon:** raise `FOHoldSec` (5–10 is a good range for a dish with obstructions).
- **Shield turns on too eagerly:** raise `FOFlapLimit`, or shorten `FOFlapWindow`.

> There's deliberately no terminal shortcut for settings. `FO-Apply` always reloads Starlink-Settings, so the script stays the single source of truth.

---

## 5. Changing which port is Starlink / MTN

1. Plug the cables into the new ports.
2. In **Starlink-Settings**, set `FOStarlinkPort` and `FOMTNPort`, for example `"ether3"` and `"ether4"`.
3. Run `FO-Apply` (or just `FO-Ports` if nothing else changed).

`FO-Ports` then:

- takes the new ports out of the LAN bridge and adds them to the `WAN` list;
- moves the DHCP clients (`FO-Starlink`, `FO-MTN`) to the new ports;
- returns any old WAN port to the LAN bridge (marked `FO-released`).

Swapping the two (Starlink on ether2, MTN on ether1) works the same way.

---

## 6. WireGuard profiles (WG-Profiles)

### 6.1 Move your current VPN into a profile (WG-Import)

This saves the WireGuard config that is live on the router (`wg-commercial`) as a profile, with no copying of keys by hand. Use it to bring your v1 VPN into v2, or any time you've changed the tunnel by hand and want to keep that config.

**Option A: with the file** (works before or after installing v2)

1. Upload `fo-wg-import.rsc` in **Files**.
2. In **Terminal**:

```routeros
/import file-name=fo-wg-import.rsc
```

This installs the `WG-Import` script and runs it once, saving the profile as `current`.

**Option B: v2 already installed** (`WG-Import` is already on the router)

```routeros
# Save as "current"
/system script run WG-Import
# Or save under a name of your choice
:global WGImportName "mullvad-lon"; /system script run WG-Import
```

What it does:

- **Reads** the private key, MTU, peer public key, preshared key, endpoint and port from the tunnel.
- **Picks the address:** if the tunnel has several (stale addresses left over from v1), it takes the newest one and lists all of them in the **Log** so you can check.
- **Merges, doesn't replace:** other profiles stay, and an existing profile with the same name is updated.
- **Backs up first:** your previous WG-Profiles is saved as `WG-Profiles-backup` (WG-Import rewrites WG-Profiles one line per profile, so hand-written notes in it are not kept). Delete the backup when you're happy.
- **Makes the imported profile the active one** (`WGActive`), since it's what the tunnel is already running.

Afterwards, run `WG-Apply` once to clear any stale addresses, then `FO-Status` to confirm a recent handshake.

### 6.2 Add a server

Open **System → Scripts → WG-Profiles**. Copy the example line, remove the leading `#`, give it a name and fill it from your provider's `.conf` file:

```routeros
:set ($WGProfiles->"proton-nl") {"priv"="<PrivateKey>";"pub"="<PublicKey>";"psk"="";"addr"="10.2.0.2/32";"host"="203.0.113.30";"port"=51820;"mtu"=1280}
```

| Key | From the .conf | Notes |
| --- | --- | --- |
| `priv` | `[Interface] PrivateKey` | |
| `addr` | `[Interface] Address` | **IPv4 part only**, for example `10.2.0.2/32` |
| `pub` | `[Peer] PublicKey` | |
| `psk` | `[Peer] PresharedKey` | `""` if your provider doesn't give one |
| `host` | `[Peer] Endpoint` before the `:` | IP or hostname |
| `port` | `[Peer] Endpoint` after the `:` | Number, no quotes |
| `mtu` | — | Keep `1280` |

Add as many lines as you like, one per server.

### 6.3 Switch server (one line)

```routeros
:global WGPick "proton-nl"; /system script run WG-Apply
```

`WG-Apply` loads the profile onto `wg-commercial`, replaces the peer, removes **all** old tunnel addresses and adds the new one, then saves the choice into WG-Profiles (`WGActive`) so it survives reboots. You can also edit `WGActive` in WG-Profiles by hand and run `WG-Apply`.

### 6.4 Check it worked

```routeros
/system script run FO-Status
```

`last handshake` should show a few seconds ago. If it says `never`, check the key, endpoint and port.

> 🔐 Profile keys are stored in the script text. Anyone with a router login that can read scripts can see them, so keep router accounts to people you trust.

---

## 7. Daily use

| Task | How |
| --- | --- |
| See everything at a glance | `/system script run FO-Status` (from WebFig **Run Script**, the result is in **Log**) |
| Pause / resume the VPN | Run **FO-VPN-Toggle**. While paused, the auto shield won't turn it back on, even after a reboot |
| Switch VPN server | `:global WGPick "name"; /system script run WG-Apply` |
| Save the live VPN as a profile | `:global WGImportName "name"; /system script run WG-Import` |
| Change any setting | Edit **Starlink-Settings** → run **FO-Apply** |
| Watch switching live | **Log**, filter `FO` |

### Test the failover without touching cables

```routeros
# Simulate Starlink failing (the probe pings into the blackhole)
/ip route disable [find comment="FO-Starlink-Monitor"]
# ...watch the Log, then simulate recovery
/ip route enable [find comment="FO-Starlink-Monitor"]
```

Expect `FO: Starlink lost, now on MTN` within about a second, and `FO: Starlink stable, back on Starlink` about `FOHoldSec` + 1 seconds after you re-enable it.

---

## 8. Captive Portal (Voucher System)

v2 handles the Hotspot/VPN conflict automatically. With `FOHotspot "auto"`, `FO-Apply` adds `hotspot=auth` to the shield rule whenever a Hotspot server exists, so unauthenticated users see the login page before their traffic enters the tunnel. **After you create (or remove) the Hotspot, run `FO-Apply` once.** The free WiFi add-on's own hotspot (`FZ`, [section 12](#12-free-wifi-freemium-add-on)) sits on a separate guest network and is ignored here.

### Step 1: Configure the Hotspot

1. **IP → Hotspot → Servers → Hotspot Setup**.
2. Follow the wizard:
   - **Hotspot Interface:** `bridge`
   - **Local Address:** leave the default, and leave "Masquerade Network" checked
   - **Certificate:** `none`
   - **IP Address of SMTP Server:** `0.0.0.0`
   - **DNS Servers:** `8.8.8.8` and `1.1.1.1`
   - **DNS Name:** for example `wifi.local`
   - **Local Hotspot User:** create a master bypass admin account
3. Run **FO-Apply**.

### Step 2: Generate vouchers

A voucher is a Hotspot user on a user profile.

1. **IP → Hotspot → User Profiles**: set bandwidth limits (for example `5M/5M`) and `Shared Users: 1`.
2. Generate codes with REST API pushes to `/rest/ip/hotspot/user`, or link the router to **Mikhmon** for bulk PDF printing.

---

## 9. System Monitoring & GUI Graphs

- **Connected devices (IPs and hostnames):** **IP → DHCP Server → Leases**.
- **Wi-Fi signal strength:** **Wireless → Registration**.
- **Real-time bandwidth:** **Interfaces**, double-click a port (Starlink, MTN or `bridge`), **Traffic** tab.
- **Historical graphs (daily/monthly):** **Tools → Graphing → Interface Rules → Add New**, leave interface `all`, then open `http://192.168.88.1/graphs/`.

---

## 10. Troubleshooting

| Symptom | Check |
| --- | --- |
| `FO-Status` says probe `unknown` | Normal for about 30s after a reboot or `FO-Apply` |
| Probe always `down`, Starlink works | **IP → Routes**: `FO-Starlink-Monitor` gateway must equal the Starlink DHCP gateway. Re-plug the Starlink cable to force a new lease |
| Constant switching while `/ping 9.9.9.9` looks clean | Loosen `FOProbeLoss` / `FOProbeMaxAvg`. Some 7.21.x builds had Netwatch ICMP false alarms, so check the changelog if this persists after an update |
| No internet when the shield is ON | Tunnel down: `FO-Status` shows the last handshake. Switch profile, or pause with `FO-VPN-Toggle` |
| Hotspot login page doesn't appear | Run `FO-Apply` after creating the Hotspot (adds `hotspot=auth`) |
| Import stops with an error | Re-run with `verbose=yes`, and note the line it stopped on |
| `not enough permissions` in Log | Re-import the installer; don't change script or scheduler policies |
| WG-Import says no interface / peer / address | Check `FOWGIf` in Starlink-Settings matches your tunnel name (**WireGuard** menu) |

---

## 11. Object reference

Everything v2 creates (comments or names):

- **Scripts:** `Starlink-Settings`, `WG-Profiles`, `FO-Apply`, `FO-Ports`, `FO-Brain`, `FO-Cooldown`, `FO-Boot`, `FO-Status`, `FO-VPN-Toggle`, `WG-Apply`, `WG-Import` (plus `WG-Profiles-backup` after an import)
- **Schedulers:** `FO-Boot` (startup), `FO-Brain` (1s), `FO-Cooldown` (`FOFlapWindow`)
- **Netwatch:** `FO-Probe`
- **Routes:** `FO-Starlink-Main`, `FO-Starlink-Monitor`, `FO-Monitor-Blackhole`, `FO-VPN-Default` (table `VPN`)
- **DHCP clients:** `FO-Starlink`, `FO-MTN`
- **Firewall:** mangle `FO-VPN-Shield`, `FO-MSS` ×2; NAT `FO-VPN-NAT`; address list `FO-Local`
- **Global variables:** `FO*`, `WGProfiles`, `WGActive`, `WGPick`, `WGImportName`

**Where to add your own exceptions:** add an address to the `FO-Local` address list (**IP → Firewall → Address Lists**) to keep it out of the VPN. Entries you add yourself are never touched by `FO-Apply`.

---

## 12. Free WiFi (freemium add-on)

An optional add-on that turns the router into a free public WiFi with a daily allowance per device. It is the first step towards WiFi reselling: paid plans can be added later on the same guest network. Every object it creates is named or commented `FZ…`.

### What guests get

- A separate WiFi network (default name **Zuma Free WiFi**) on its own subnet (`10.77.0.0/23`).
- **auto** login (default): guests are online as soon as they join, and the page only appears when they hit a limit. **click** login shows a "Connect free" page about once a day.
- A daily allowance per device: online time, data, and speed. The page says when it renews.
- Guests never see the words Starlink or MTN. When service is paused, the page says "short break" or "closed right now".

### How devices are told apart

Every device is a Hotspot user named after its **MAC address** (the IP address is not used, because it changes). Phones use a random MAC, but by default they keep the same one for each WiFi network, so a phone keeps its allowance all day. Someone who deliberately forgets the network, or turns on a rotating MAC, gets a fresh allowance. The **total** speed cap for all guests keeps that cheap for you. Devices that have left are forgotten at the daily renewal, so the user list stays short.

### Security

- Guests can reach the router only for DHCP, DNS and the login page. Winbox, WebFig, SSH, the API, MAC Winbox, MAC Telnet and neighbour discovery are all closed to them, over both IPv4 and IPv6.
- Guests can't reach your LAN, your VPN networks, or the admin pages of the Starlink dish or the MTN router (all private and CGNAT ranges are blocked).
- Guests can't see each other: client isolation is on for each radio, and a bridge filter blocks guest-to-guest traffic across radios.
- Your own devices stay fast: all guests together are capped at `FZTotalDown` / `FZTotalUp`.
- Guest queues use fq-codel, so pages and calls stay responsive even while a guest is using their full speed.

### Install

Install or upgrade the failover first (`fo-install-v2.rsc`), then:

```routeros
/import file-name=fz-install.rsc
/system script run FZ-Status
```

Re-importing is safe: your **FreeWiFi-Settings** are kept. To take the add-on off completely, run `/import file-name=fz-remove.rsc`. The failover and your VPN profiles are not touched.

### The control panel (FreeWiFi-Settings)

All settings live in **System → Scripts → FreeWiFi-Settings**. Change the values, then run **FZ-Apply**. In WebFig or Winbox that means opening the script, editing, pressing OK, then opening **FZ-Apply** and pressing **Run Script**.

| Setting | Default | Meaning |
| --- | --- | --- |
| `FZEnabled` | `"yes"` | `"no"` switches the guest WiFi off. `FZ-Toggle` flips it without editing |
| `FZHours` | `"always"` | Opening hours such as `"06:00-23:00"`. Overnight works (`"18:00-02:00"`). Needs the clock synced (NTP is switched on for you) |
| `FZBrand` / `FZSSID` | `Zuma WiFi` / `Zuma Free WiFi` | Name on the page / WiFi network name |
| `FZWiFiPass` | `""` | `""` = open network, or a password of 8+ characters |
| `FZRadios` | `"auto"` | Radios that carry the guest WiFi, e.g. `"wlan1,wlan2"` |
| `FZLogin` | `"auto"` | `"auto"` = no page until a limit is hit, `"click"` = "Connect free" button |
| `FZDailyTime` | `"1h"` | Online time per device per day (`"0"` = no limit). The clock stops after `FZIdle` without traffic |
| `FZDailyMB` | `300` | Data per device per day in MB (`0` = no limit) |
| `FZSpeedDown` / `FZSpeedUp` | `2M` / `1M` | Speed per device |
| `FZTotalDown` / `FZTotalUp` | `10M` / `3M` | All guests together |
| `FZResetTime` | `"00:00"` | When the daily allowance renews |
| `FZPoolMB` | `0` | Daily data for **all** guests together on Starlink, in MB (`0` = no cap). When it is used up, guests see "used up today's data" until `FZResetTime` |
| `FZBackupPoolMB` | `1024` | Daily data for **all** guests together on MTN, in MB (`0` = no cap). When it is used up, guests pause while on MTN and are back as soon as Starlink is |
| `FZBackup` | `"short"` | What guests do when Starlink drops (see below) |
| `FZGraceSec` | `60` | How long a drop counts as "short" |
| `FZBackupMB`, `FZBackupDown/Up`, `FZBackupTotalDown/Up` | `50`, `512k/256k`, `2M/1M` | Lower limits on MTN (only with `"always"`) |
| `FZVPN` | `"off"` | VPN for guest traffic (see below) |
| `FZWGProfile` / `FZWGIf` | `""` / `wg-guest` | Profile and tunnel name for `FZVPN "own"` |
| `FZGateway`, `FZNetwork`, `FZPool`, `FZLease` | `10.77.0.1`, `10.77.0.0/23`, … | Guest network. Only change it if it clashes |

### Daily data caps for all guests (FZPoolMB, FZBackupPoolMB)

Every second the router counts all guest traffic (both directions, VPN traffic included) and adds it to the link that is carrying it at that moment. You pay for MTN by the GB, so it has a cap by default (`FZBackupPoolMB 1024`). Starlink has no cap by default (`FZPoolMB 0`).

- **MTN cap used up:** guests pause while on MTN (the page says "short break") and are back as soon as Starlink is. This applies in `"short"` mode too, during the grace period.
- **Starlink cap used up:** guests see "Free WiFi has used up today's data. It is back at …" until `FZResetTime`.
- Both counts start again at `FZResetTime` (or when you run `FZ-Reset`). They are saved every 10 minutes, so a reboot loses at most 10 minutes of counting.
- `FZ-Status` shows the usage, for example `Guests today: Starlink 812 MB of no cap, MTN 240 MB of 1024 MB`.
- The count is what guests send and receive. Your MTN bill can be a little higher than this count because of VPN and protocol overhead (a few percent), so leave some margin.

### When Starlink drops (FZBackup)

| `FZBackup` | Short drop (under `FZGraceSec`) | Long drop |
| --- | --- | --- |
| `"never"` | Guest traffic pauses (Starlink only) | The page says "short break" until Starlink is back |
| `"short"` (default) | Guests ride MTN | The page says "short break" until Starlink is back |
| `"always"` | Guests ride MTN | Guests stay online with the backup limits |

When Starlink is back (after the failover's `FOHoldSec`), guests return to normal by themselves.

### VPN for guests (FZVPN)

| `FZVPN` | Guest traffic |
| --- | --- |
| `"off"` | Straight out |
| `"shield"` | Follows the LAN VPN shield: in the tunnel whenever the LAN is |
| `"lan"` | Always in the LAN's tunnel (`FOWGIf`) |
| `"own"` | Always in a separate tunnel (`FZWGIf`) built from the WG-Profiles profile in `FZWGProfile`. Use a different profile (a different key) from the LAN's, because two tunnels can't share one key |

While a tunnel is paused (`FO-VPN-Toggle`, or the interface disabled), guests go straight out.

### Daily use

| Task | Command |
| --- | --- |
| Status | `/system script run FZ-Status` |
| Switch free WiFi on/off | `/system script run FZ-Toggle` |
| Apply changed settings | `/system script run FZ-Apply` |
| Renew everyone's allowance now | `/system script run FZ-Reset` |
| See who is online | **IP → Hotspot → Active** (server `FZ`) |
| Block one device for good | **IP → Hotspot → Users**: open its MAC, set its comment to anything other than `FZ-Auto`, and disable it |

`FZ-Status` reports one of these states:

- **open**: normal.
- **backup**: on MTN with the backup limits.
- **full**: the Starlink cap for all guests (`FZPoolMB`) is used up.
- **offline**: Starlink has been down too long, or the MTN cap (`FZBackupPoolMB`) is used up while on MTN.
- **closed**: outside opening hours, or the clock is not synced yet.
- **off**: switched off.

### Guest pages

The page sources are in `src/portal/` in the repository. `FZ-Page` writes them into the hotspot folder (`fz/`) each time the state changes, so edits made on the router are overwritten. Change the files in the repository and rebuild instead.

### Free WiFi troubleshooting

| Symptom | Check |
| --- | --- |
| State stays `closed` with `FZHours` set | **System → NTP Client** must show `synchronized` |
| No guest WiFi network appears | `FZ-Apply` logs which radios it used. Set `FZRadios` by hand, and check that the main WiFi is enabled |
| Guests join but get no internet | `FZ-Status`: is `Traffic held` "yes"? (state not `open`, or `FZBackup "never"` during a drop) |
| A guest says the allowance is used up | **IP → Hotspot → Users**: their MAC entry shows uptime and bytes. Run `FZ-Reset` to renew everyone |
| `FZ-Apply` stops with a message | It checks every setting first and names the one to fix. Nothing is changed when it stops there |

### Free WiFi objects

- **Scripts:** `FreeWiFi-Settings`, `FZ-Apply`, `FZ-Tick`, `FZ-Mode`, `FZ-Page`, `FZ-Reset`, `FZ-Toggle`, `FZ-Status`
- **Schedulers:** `FZ-Tick` (1s), `FZ-Reset` (daily at `FZResetTime`; its comment holds today's guest usage)
- **Network:** bridge `fz-bridge`, WiFi interfaces `fz-<radio>`, address/pool/DHCP `fz-pool` / `fz-dhcp`, bridge filter `FZ`
- **Hotspot:** server and profile `FZ`, user profile `FZ-Free`, users with comment `FZ-Auto`, pages in `fz/`
- **Firewall:** filter `FZ-In`, `FZ-Fwd`, `FZ-Hold`; mangle `FZ-VPN`, `FZ-MSS`, `FZ-Count-Up`, `FZ-Count-Down` (data cap counters); NAT `FZ-VPN-NAT`; address lists `FZ-Net`, `FZ-Block`; IPv6 filter `FZ-In`
- **Queue:** `FZ-Guests` (parent of one queue per device), queue type `FZ-fq` (fq-codel)
- **VPN (own mode):** interface `FZWGIf`, routing table `FZ-VPN`, route `FZ-VPN-Default`

---

## Appendix A: Script sources

These are the exact scripts the installer creates. Use them to read what each one does, or to create the scripts by hand in **System → Scripts → Add New** (name, tick the policies shown, paste the source) if you can't use `/import`. For a manual setup, also create **WG-Profiles** (policies `read, write, policy, test`) from the template in Appendix B, then run `FO-Apply` and `FO-Boot`.

### A.1 Starlink-Settings

Policies: `read, write, policy, test`

```routeros
# ================================================================
#  STARLINK / MTN FAILOVER SETTINGS  (FO v2)
#  1. Change the values below.  2. Run the FO-Apply script.
#  Keep the quotes where they are. Lines starting with # are notes.
# ================================================================

# ---- Ports -------------------------------------------------------
# Port the Starlink Mini is plugged into
:global FOStarlinkPort "ether1"
# Port the MTN 4G router is plugged into
:global FOMTNPort "ether2"
# LAN bridge (a port that stops being WAN is put back here)
:global FOLANBridge "bridge"
# LAN subnet (never sent into the VPN)
:global FOLANSubnet "192.168.88.0/24"

# ---- Starlink sensor (ping stream through Starlink only) ---------
# Do NOT use this host as a DNS server
:global FOMonitorHost "9.9.9.9"
# A new burst of pings starts this often
:global FOProbeInterval "1s"
# Pings per burst, and the gap between them
:global FOProbeCount 5
:global FOProbeSpacing "100ms"
# How long to wait for each reply
:global FOProbeTimeout "500ms"
# Starlink counts as DOWN when loss in a burst passes this percent...
:global FOProbeLoss 50
# ...or when the average ping goes above this
:global FOProbeMaxAvg "300ms"

# ---- Switching ---------------------------------------------------
# Seconds Starlink must stay healthy before traffic moves back
:global FOHoldSec 2
# Route distance of the MTN backup route (must be above 1)
:global FOMTNDistance 2

# ---- VPN shield --------------------------------------------------
# "auto"   = turn on after FOFlapLimit drops within FOFlapWindow
# "always" = keep LAN traffic in the VPN all the time
# "off"    = never put LAN traffic in the VPN
:global FOShieldMode "auto"
:global FOFlapLimit 2
:global FOFlapWindow "10m"
# WireGuard interface used by the shield
:global FOWGIf "wg-commercial"
# TCP MSS inside the tunnel (MTU 1280 -> 1240)
:global FOMSS 1240
# Captive portal support: "auto" (detect Hotspot), "yes" or "no"
:global FOHotspot "auto"

# ---- DNS ---------------------------------------------------------
:global FODNS "8.8.8.8,1.1.1.1"
```

### A.2 FO-Ports

Policies: `read, write, policy, test`

```routeros
# FO-Ports: makes FOStarlinkPort and FOMTNPort the two WAN ports.
# A port that used to be WAN and no longer is goes back to the LAN bridge.
# Run it on WiFi (or a LAN port you are NOT changing).
/system script run Starlink-Settings
:global FOStarlinkPort; :global FOMTNPort; :global FOMTNDistance; :global FOLANBridge

:local sl $FOStarlinkPort
:local mt $FOMTNPort
:if ($sl = $mt) do={ :error "FO-Ports: Starlink and MTN must use different ports" }
:foreach p in=[:toarray ($sl . "," . $mt)] do={
  :if ([:len [/interface find name=$p]] = 0) do={ :error ("FO-Ports: there is no interface called " . $p) }
}

# Which ports were WAN before?
:local oldS ""
:local oldM ""
:foreach c in=[/ip dhcp-client find comment="FO-Starlink"] do={ :set oldS [/ip dhcp-client get $c interface] }
:foreach c in=[/ip dhcp-client find comment="FO-MTN"] do={ :set oldM [/ip dhcp-client get $c interface] }
:local changed (($oldS != $sl) || ($oldM != $mt))

# 1. Give retired WAN ports back to the LAN
:foreach p in=[:toarray ($oldS . "," . $oldM)] do={
  :if ($p != "" && $p != $sl && $p != $mt) do={
    /interface list member remove [find list="WAN" interface=$p]
    :if ([:len [/interface bridge port find interface=$p]] = 0) do={
      /interface bridge port add bridge=$FOLANBridge interface=$p comment="FO-released"
    }
    :log warning ("FO-Ports: " . $p . " is a LAN port again")
  }
}

# 2. Take the WAN ports out of the LAN and into the WAN list
:foreach p in=[:toarray ($sl . "," . $mt)] do={
  /interface bridge port remove [find interface=$p]
  :if ([:len [/interface list member find list="WAN" interface=$p]] = 0) do={
    /interface list member add list="WAN" interface=$p
  }
}

# 3. DHCP clients. Starlink keeps our routes pointed at its live gateway.
:local slScript ":if (\$bound=1) do={ /ip route set [find comment~\"^FO-Starlink-\"] gateway=\$\"gateway-address\" }"
:if ($changed) do={
  /ip dhcp-client remove [find comment="FO-Starlink"]
  /ip dhcp-client remove [find comment="FO-MTN"]
  /ip dhcp-client remove [find interface=$sl]
  /ip dhcp-client remove [find interface=$mt]
  /ip dhcp-client add interface=$sl add-default-route=no use-peer-dns=no use-peer-ntp=no script=$slScript comment="FO-Starlink"
  /ip dhcp-client add interface=$mt add-default-route=yes default-route-distance=$FOMTNDistance use-peer-dns=no use-peer-ntp=no comment="FO-MTN"
  :log warning ("FO-Ports: Starlink=" . $sl . " MTN=" . $mt)
} else={
  /ip dhcp-client set [find comment="FO-Starlink"] add-default-route=no script=$slScript
  /ip dhcp-client set [find comment="FO-MTN"] default-route-distance=$FOMTNDistance
}
```

### A.3 FO-Apply

Policies: `read, write, policy, test`

```routeros
# FO-Apply: applies everything in Starlink-Settings. Safe to run any time.
/system script run Starlink-Settings
:global FOStarlinkPort; :global FOMTNPort; :global FOLANSubnet; :global FOMonitorHost
:global FOProbeInterval; :global FOProbeCount; :global FOProbeSpacing; :global FOProbeTimeout
:global FOProbeLoss; :global FOProbeMaxAvg; :global FOHoldSec; :global FOShieldMode; :global FOFlapWindow
:global FOWGIf; :global FOMSS; :global FOHotspot; :global FODNS
:global FOState; :global FOUpTicks; :global FOFlaps

# 1. Ports and DHCP clients
/system script run FO-Ports

# 2. Starlink gateway: from DHCP, else the existing route, else the Starlink default
#    (waits up to 5s for a fresh DHCP lease after a port change)
:local n 0
:do {
  :while ($n < 10 && [/ip dhcp-client get [:pick [/ip dhcp-client find comment="FO-Starlink"] 0] status] != "bound") do={ :delay 500ms; :set n ($n + 1) }
} on-error={}
:local gw ""
:do { :set gw [:tostr [/ip dhcp-client get [:pick [/ip dhcp-client find comment="FO-Starlink"] 0] gateway]] } on-error={}
:if ($gw = "") do={ :do { :set gw [:tostr [/ip route get [:pick [/ip route find comment="FO-Starlink-Main"] 0] gateway]] } on-error={} }
:if ($gw = "") do={ :set gw "192.168.1.1" }

# 3. Routes. The monitor host can only ever be reached through Starlink.
:if ([:len [/ip route find comment="FO-Starlink-Main"]] = 0) do={
  /ip route add dst-address=0.0.0.0/0 gateway=$gw distance=1 comment="FO-Starlink-Main"
}
/ip route remove [find comment="FO-Starlink-Monitor"]
/ip route remove [find comment="FO-Monitor-Blackhole"]
/ip route add dst-address=($FOMonitorHost . "/32") gateway=$gw distance=1 comment="FO-Starlink-Monitor"
/ip route add dst-address=($FOMonitorHost . "/32") blackhole distance=10 comment="FO-Monitor-Blackhole"

# 4. Sensor. Netwatch pulls the Starlink route itself the moment a burst fails.
/tool netwatch remove [find comment="FO-Probe"]
:local down (":if ([/interface get [find name=\"" . $FOMTNPort . "\"] running]) do={ /ip route disable [find comment=\"FO-Starlink-Main\"] }")
/tool netwatch add host=$FOMonitorHost type=icmp interval=$FOProbeInterval timeout=$FOProbeTimeout \
  packet-count=$FOProbeCount packet-interval=$FOProbeSpacing thr-loss-percent=$FOProbeLoss thr-avg=$FOProbeMaxAvg \
  early-failure-detection=yes startup-delay=30s up-script="" down-script=$down comment="FO-Probe"

# 5. VPN plumbing
:local wg $FOWGIf
:if ([:len [/interface wireguard find name=$wg]] = 0) do={ /interface wireguard add name=$wg mtu=1280 comment="FO-WG" }
:if ([:len [/routing table find name="VPN"]] = 0) do={ /routing table add name=VPN fib }
/ip route remove [find comment="FO-VPN-Default"]
/ip route add dst-address=0.0.0.0/0 gateway=$wg routing-table=VPN comment="FO-VPN-Default"
/ip firewall nat remove [find comment="FO-VPN-NAT"]
/ip firewall nat add chain=srcnat out-interface=$wg action=masquerade comment="FO-VPN-NAT"

# Local networks that never go into the VPN (add your own to list FO-Local)
/ip firewall address-list remove [find list="FO-Local" comment="FO-Setting"]
/ip firewall address-list add list="FO-Local" address=$FOLANSubnet comment="FO-Setting"

# MSS clamp only for tunnel traffic, so direct traffic keeps full speed
/ip firewall mangle remove [find comment="FO-MSS"]
:local mssRange (($FOMSS + 1) . "-65535")
/ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn out-interface=$wg tcp-mss=$mssRange action=change-mss new-mss=$FOMSS passthrough=yes comment="FO-MSS"
/ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn in-interface=$wg tcp-mss=$mssRange action=change-mss new-mss=$FOMSS passthrough=yes comment="FO-MSS"

# Shield rule (rebuilt, keeps its current on/off state)
:local on false
:foreach r in=[/ip firewall mangle find comment="FO-VPN-Shield"] do={
  :if ([/ip firewall mangle get $r disabled] = false) do={ :set on true }
}
/ip firewall mangle remove [find comment="FO-VPN-Shield"]
:local hs false
:if ($FOHotspot = "yes") do={ :set hs true }
# (the free WiFi hotspot "FZ" is on its own network and does not count)
:if ($FOHotspot = "auto" && [:len [/ip hotspot find where name!="FZ"]] > 0) do={ :set hs true }
:if ($hs) do={
  /ip firewall mangle add chain=prerouting src-address-list=FO-Local dst-address-list=!FO-Local hotspot=auth \
    action=mark-routing new-routing-mark=VPN passthrough=yes disabled=yes comment="FO-VPN-Shield"
} else={
  /ip firewall mangle add chain=prerouting src-address-list=FO-Local dst-address-list=!FO-Local \
    action=mark-routing new-routing-mark=VPN passthrough=yes disabled=yes comment="FO-VPN-Shield"
}
:local wgOn ([/interface wireguard get [:pick [/interface wireguard find name=$wg] 0] disabled] = false)
:if ($FOShieldMode = "always") do={ :set on true }
:if ($FOShieldMode = "off" || $wgOn = false) do={ :set on false }
:if ($on) do={ /ip firewall mangle enable [find comment="FO-VPN-Shield"] }

# FastTrack skips mangle rules, so it stays off
/ip firewall filter disable [find action="fasttrack-connection"]

# 6. DNS
/ip dns set servers=$FODNS allow-remote-requests=yes

# 7. Schedulers (added once, then only the cooldown interval is updated)
:if ([:len [/system scheduler find name="FO-Boot"]] = 0) do={
  /system scheduler add name="FO-Boot" start-time=startup interval=0 on-event="FO-Boot" policy=read,write,policy,test
}
:if ([:len [/system scheduler find name="FO-Brain"]] = 0) do={
  /system scheduler add name="FO-Brain" start-date=[/system clock get date] start-time=[/system clock get time] interval=1s on-event="FO-Brain" policy=read,write,policy,test
}
:if ([:len [/system scheduler find name="FO-Cooldown"]] = 0) do={
  /system scheduler add name="FO-Cooldown" start-date=[/system clock get date] start-time=[/system clock get time] interval=$FOFlapWindow on-event="FO-Cooldown" policy=read,write,policy,test
} else={
  /system scheduler set [find name="FO-Cooldown"] interval=$FOFlapWindow
}

# 8. Fresh runtime state
:set FOState "up"
:set FOUpTicks 0
:if ([:typeof $FOFlaps] = "nothing") do={ :set FOFlaps 0 }
/ip route enable [find comment="FO-Starlink-Main"]
:log warning ("FO-Apply: done. Starlink=" . $FOStarlinkPort . " MTN=" . $FOMTNPort . " hold=" . $FOHoldSec . "s shield=" . $FOShieldMode)
```

### A.4 FO-Brain

Policies: `read, write, policy, test`

```routeros
# FO-Brain: runs every second. Netwatch does the fast cut-over;
# this handles the switch back, MTN loss and the VPN shield.
:global FOMTNPort; :global FOHoldSec; :global FOShieldMode; :global FOFlapLimit; :global FOWGIf
:global FOState; :global FOUpTicks; :global FOFlaps
:if ([:typeof $FOHoldSec] = "nothing") do={ /system script run Starlink-Settings }
:if ([:typeof $FOState] = "nothing") do={ :set FOState "up"; :set FOUpTicks 0; :set FOFlaps 0 }

:local nw [/tool netwatch get [find comment="FO-Probe"] status]
:local rt [:pick [/ip route find comment="FO-Starlink-Main"] 0]
:local rtOff [/ip route get $rt disabled]
:local mtn [/interface get [find name=$FOMTNPort] running]

# MTN cable/link gone: never keep traffic off Starlink with nowhere to go
:if ($rtOff && !$mtn) do={
  /ip route enable $rt
  :set rtOff false
  :log warning "FO: MTN link down, Starlink route restored"
}

# Backup in case a burst failed between Netwatch runs
:if ($nw = "down") do={
  :set FOUpTicks 0
  :if ($mtn && !$rtOff) do={ /ip route disable $rt; :set rtOff true }
}

# New drop
:if ($FOState = "up" && ($nw = "down" || $rtOff)) do={
  :set FOState "down"
  :set FOFlaps ($FOFlaps + 1)
  :local via "MTN"
  :if (!$mtn) do={ :set via "nothing (MTN link down)" }
  :log warning ("FO: Starlink lost, now on " . $via . ". Drops this window: " . $FOFlaps)
  :if ($FOShieldMode = "auto" && $FOFlaps >= $FOFlapLimit) do={
    :if ([/interface wireguard get [find name=$FOWGIf] disabled]) do={
      :log warning "FO: VPN shield skipped (VPN paused)"
    } else={
      /ip firewall mangle enable [find comment="FO-VPN-Shield"]
      :log warning "FO: VPN shield ON"
    }
  }
}

# Recovery: Starlink must pass FOHoldSec checks in a row
:if ($FOState = "down" && $nw = "up") do={
  :set FOUpTicks ($FOUpTicks + 1)
  :if ($FOUpTicks >= $FOHoldSec) do={
    /ip route enable $rt
    :set FOState "up"
    :set FOUpTicks 0
    :log warning "FO: Starlink stable, back on Starlink"
  }
}
```

### A.5 FO-Cooldown

Policies: `read, write, policy, test`

```routeros
# FO-Cooldown: runs every FOFlapWindow. Turns the auto shield off after a quiet window.
:global FOFlaps; :global FOFlapLimit; :global FOShieldMode
:if ($FOShieldMode = "auto" && [:tonum $FOFlaps] < [:tonum $FOFlapLimit]) do={
  :if ([:len [/ip firewall mangle find comment="FO-VPN-Shield" disabled=no]] > 0) do={
    /ip firewall mangle disable [find comment="FO-VPN-Shield"]
    :log warning "FO: quiet window, VPN shield OFF"
  }
}
:set FOFlaps 0
```

### A.6 FO-Boot

Policies: `read, write, policy, test`

```routeros
# FO-Boot: runs once at startup. Loads settings and starts on Starlink.
/system script run Starlink-Settings
/system script run WG-Profiles
:global FOState "up"
:global FOUpTicks 0
:global FOFlaps 0
/ip route enable [find comment="FO-Starlink-Main"]
:log info "FO: boot init done"
```

### A.7 FO-VPN-Toggle

Policies: `read, write, policy, test`

```routeros
# FO-VPN-Toggle: pause or resume the VPN.
# While paused, the auto shield will not switch it back on (survives reboot).
:global FOWGIf; :global FOShieldMode
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }
:local i [:pick [/interface wireguard find name=$FOWGIf] 0]
:if ([/interface wireguard get $i disabled]) do={
  /interface wireguard enable $i
  :if ($FOShieldMode != "off") do={ /ip firewall mangle enable [find comment="FO-VPN-Shield"] }
  :log warning "FO: VPN resumed (shield on, auto mode active)"
} else={
  /interface wireguard disable $i
  /ip firewall mangle disable [find comment="FO-VPN-Shield"]
  :log warning "FO: VPN paused (auto shield suspended)"
}
```

### A.8 FO-Status

Policies: `read, write, policy, test`

```routeros
# FO-Status: one-screen summary. Prints in Terminal and writes to the Log
# (so it also works from WebFig "Run Script").
:global FOStarlinkPort; :global FOMTNPort; :global FOShieldMode; :global FOWGIf; :global FOHoldSec
:global FOFlaps; :global WGActive; :global WGProfiles
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }
:if ([:typeof $WGActive] = "nothing") do={ /system script run WG-Profiles }
:local out do={ :put $1; :log info ("FO-Status: " . $1) }

:local nw [/tool netwatch get [find comment="FO-Probe"] status]
:local wan "Starlink"
:if ([/ip route get [find comment="FO-Starlink-Main"] disabled]) do={ :set wan "MTN (backup)" }
:local sh "OFF"
:if ([:len [/ip firewall mangle find comment="FO-VPN-Shield" disabled=no]] > 0) do={ :set sh "ON" }
:local hsk "never"
:foreach p in=[/interface wireguard peers find interface=$FOWGIf] do={
  :local h [/interface wireguard peers get $p last-handshake]
  :if ([:typeof $h] != "nil" && [:typeof $h] != "nothing") do={ :set hsk ([:tostr $h] . " ago") }
}
:local names ""
:foreach k,v in=$WGProfiles do={ :set names ($names . $k . " ") }

$out ("Internet via    : " . $wan)
$out ("Starlink probe  : " . $nw . " on " . $FOStarlinkPort)
$out ("MTN link        : " . [/interface get [find name=$FOMTNPort] running] . " on " . $FOMTNPort)
$out ("Switch-back     : after " . $FOHoldSec . "s healthy")
$out ("VPN shield      : " . $sh . " (mode " . $FOShieldMode . ")")
$out ("VPN paused      : " . [/interface wireguard get [find name=$FOWGIf] disabled])
$out ("VPN profile     : " . $WGActive . ", last handshake " . $hsk)
$out ("Profiles        : " . $names)
$out ("Drops in window : " . $FOFlaps)
```

### A.9 WG-Apply

Policies: `read, write, policy, test, sensitive`

```routeros
# WG-Apply: loads a profile from WG-Profiles onto the VPN interface.
#   Use the WGActive profile:   /system script run WG-Apply
#   Switch to another one:      :global WGPick "proton-nl"; /system script run WG-Apply
# A pick is saved back into WG-Profiles, so it survives reboots.
/system script run WG-Profiles
:global WGProfiles; :global WGActive; :global WGPick; :global FOWGIf
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }

:local name $WGActive
:if ([:typeof $WGPick] = "str") do={ :if ($WGPick != "") do={ :set name $WGPick } }
:set WGPick ""
:local p ($WGProfiles->$name)
:if ([:typeof $p] != "array") do={ :error ("WG-Apply: no profile called '" . $name . "'") }
:local mtu ($p->"mtu")
:if ([:typeof $mtu] = "nothing") do={ :set mtu 1280 }
:local psk ($p->"psk")
:if ([:typeof $psk] = "nothing") do={ :set psk "" }

:local wg $FOWGIf
:if ([:len [/interface wireguard find name=$wg]] = 0) do={ /interface wireguard add name=$wg }
/interface wireguard set [find name=$wg] private-key=($p->"priv") mtu=$mtu
/interface wireguard peers remove [find interface=$wg]
/interface wireguard peers add interface=$wg public-key=($p->"pub") endpoint-address=($p->"host") \
  endpoint-port=($p->"port") allowed-address=0.0.0.0/0 persistent-keepalive=25s comment=("FO-WG " . $name)
:if ($psk != "") do={ /interface wireguard peers set [find interface=$wg] preshared-key=$psk }

# Exactly one address on the tunnel (stale /32s break return traffic)
/ip address remove [find interface=$wg]
/ip address add address=($p->"addr") interface=$wg comment=("FO-WG " . $name)

# Save the choice into WG-Profiles
:if ($name != $WGActive) do={
  :local key ":global WGActive \""
  :local src [/system script get [find name="WG-Profiles"] source]
  :local a [:find $src $key]
  :if ([:typeof $a] = "num") do={
    :local s ($a + [:len $key])
    :local e ($s + [:len $WGActive])
    :if ([:pick $src $s $e] = $WGActive) do={
      /system script set [find name="WG-Profiles"] source=([:pick $src 0 $s] . $name . [:pick $src $e [:len $src]])
    }
  }
  :set WGActive $name
}
:log warning ("WG-Apply: VPN now uses profile " . $name)
```

### A.10 WG-Import

Policies: `read, write, policy, test, sensitive`

```routeros
# WG-Import: saves the WireGuard config that is live on the router as a
# profile in WG-Profiles and makes it the active one. Other profiles are kept.
#   Save as "current":       /system script run WG-Import
#   Save under a name:       :global WGImportName "mullvad-lon"; /system script run WG-Import
:global FOWGIf; :global WGImportName; :global WGProfiles; :global WGActive
:if ([:len [/system script find name="Starlink-Settings"]] > 0) do={ /system script run Starlink-Settings }
:local wg $FOWGIf
:if ([:typeof $wg] != "str" || $wg = "") do={ :set wg "wg-commercial" }
:local name "current"
:if ([:typeof $WGImportName] = "str") do={ :if ($WGImportName != "") do={ :set name $WGImportName } }
:set WGImportName ""
:if ([:typeof [:find $name "\""]] = "num" || [:typeof [:find $name "\\"]] = "num") do={ :error "WG-Import: the profile name cannot contain quotes or backslashes" }

# 1. Read the live config
:local i [:pick [/interface wireguard find name=$wg] 0]
:if ([:typeof $i] = "nil") do={ :error ("WG-Import: there is no WireGuard interface called " . $wg) }
:local peers [/interface wireguard peers find interface=$wg]
:if ([:len $peers] = 0) do={ :error ("WG-Import: " . $wg . " has no peer to import") }
:if ([:len $peers] > 1) do={ :log warning ("WG-Import: " . $wg . " has " . [:len $peers] . " peers, importing the first one") }
:local pr [:pick $peers 0]
:local ads [/ip address find interface=$wg]
:if ([:len $ads] = 0) do={ :error ("WG-Import: " . $wg . " has no IPv4 address to import") }
# Newest address = the one added last (older ones are usually stale)
:local ad [:pick $ads ([:len $ads] - 1)]
:if ([:len $ads] > 1) do={
  :local all ""
  :foreach a in=$ads do={ :set all ($all . [/ip address get $a address] . " ") }
  :log warning ("WG-Import: several tunnel addresses (" . $all . "), using " . [/ip address get $ad address] . ". Check it, then run WG-Apply to remove the others")
}
:local psk [/interface wireguard peers get $pr preshared-key]
:if ([:typeof $psk] != "str") do={ :set psk "" }
:local prof [:toarray ""]
:set ($prof->"priv") [/interface wireguard get $i private-key]
:set ($prof->"pub") [/interface wireguard peers get $pr public-key]
:set ($prof->"psk") $psk
:set ($prof->"addr") [:tostr [/ip address get $ad address]]
:set ($prof->"host") [:tostr [/interface wireguard peers get $pr endpoint-address]]
:set ($prof->"port") [/interface wireguard peers get $pr endpoint-port]
:set ($prof->"mtu") [/interface wireguard get $i mtu]

# 2. Merge with the existing profiles
:local old ""
:if ([:len [/system script find name="WG-Profiles"]] > 0) do={
  :set old [/system script get [find name="WG-Profiles"] source]
  /system script run WG-Profiles
}
:if ([:typeof $WGProfiles] != "array") do={ :set WGProfiles [:toarray ""] }
:set ($WGProfiles->$name) $prof

# 3. Rewrite WG-Profiles (one line per profile)
:local body ""
:foreach k,v in=$WGProfiles do={
  :local mtu ($v->"mtu")
  :if ([:typeof $mtu] = "nothing") do={ :set mtu 1280 }
  :local pk ($v->"psk")
  :if ([:typeof $pk] = "nothing") do={ :set pk "" }
  :set body ($body . ":set (\$WGProfiles->\"" . $k . "\") {\"priv\"=\"" . ($v->"priv") . "\";\"pub\"=\"" . ($v->"pub") . "\";\"psk\"=\"" . $pk . "\";\"addr\"=\"" . ($v->"addr") . "\";\"host\"=\"" . ($v->"host") . "\";\"port\"=" . ($v->"port") . ";\"mtu\"=" . $mtu . "}\n")
}
:local head "# ================================================================\n#  WIREGUARD PROFILES (FO v2)\n#  One :set line per VPN server. Copy the example line, remove the #,\n#  give it a name and paste the values from your provider's .conf:\n#    priv = [Interface] PrivateKey     addr = [Interface] Address (IPv4 only)\n#    pub  = [Peer] PublicKey           host = Endpoint IP (before the :)\n#    psk  = [Peer] PresharedKey or \"\"  port = Endpoint port (after the :)\n#    mtu  = 1280\n#  Switch server:  :global WGPick \"name\"; /system script run WG-Apply\n# ================================================================\n:global WGProfiles [:toarray \"\"]\n"
:local ex "#:set (\$WGProfiles->\"example\") {\"priv\"=\"PRIVATE_KEY\";\"pub\"=\"SERVER_PUBLIC_KEY\";\"psk\"=\"\";\"addr\"=\"10.2.0.2/32\";\"host\"=\"203.0.113.10\";\"port\"=51820;\"mtu\"=1280}\n"
:local tail "\n# Profile WG-Apply uses when no pick is given\n:global WGActive \""
:local src ($head . $body . $ex . $tail . $name . "\"\n")
:if ($old != "") do={
  /system script remove [find name="WG-Profiles-backup"]
  /system script add name="WG-Profiles-backup" policy=read source=("# Copy of WG-Profiles before WG-Import. Not used by anything; delete when happy.\n" . $old)
  /system script set [find name="WG-Profiles"] source=$src
} else={
  /system script add name="WG-Profiles" policy=read,write,policy,test source=$src
}
:set WGActive $name
:log warning ("WG-Import: saved " . $wg . " as profile '" . $name . "' (endpoint " . ($prof->"host") . ":" . ($prof->"port") . ", address " . ($prof->"addr") . ")")
:put ("Saved " . $wg . " as WireGuard profile '" . $name . "'. Address " . ($prof->"addr") . ", endpoint " . ($prof->"host") . ":" . ($prof->"port"))
```

### A.11 FreeWiFi-Settings

Policies: `read, write, policy, test`

```routeros
# ================================================================
#  FREE WIFI (FREEMIUM) SETTINGS  (FZ v1)
#  1. Change the values below.  2. Run the FZ-Apply script.
#  Keep the quotes where they are. Lines starting with # are notes.
#  Guests only ever see FZBrand / FZSSID. Your links are never named.
# ================================================================

# ---- On / off and opening hours ---------------------------------
# "yes" = free WiFi on, "no" = guest WiFi switched off
# (quick switch without editing: /system script run FZ-Toggle)
:global FZEnabled "yes"
# "always", or opening hours like "06:00-23:00" (overnight: "18:00-02:00")
:global FZHours "always"

# ---- What guests see ---------------------------------------------
:global FZBrand "Zuma WiFi"
:global FZSSID "Zuma Free WiFi"
# Guest WiFi password. "" = open network (normal for free WiFi)
:global FZWiFiPass ""
# Radios that carry the guest WiFi: "auto" (all) or e.g. "wlan1,wlan2"
:global FZRadios "auto"

# ---- How guests connect ------------------------------------------
# "auto"  = online straight away; the page only shows when a limit is hit
# "click" = a page with a "Connect free" button (about once a day)
:global FZLogin "auto"

# ---- Free allowance, per device, per day --------------------------
# Online time per day ("0" = no time limit)
:global FZDailyTime "1h"
# Data per day in MB (0 = no data limit)
:global FZDailyMB 300
# Speed per device
:global FZSpeedDown "2M"
:global FZSpeedUp "1M"
# All free devices together (keeps your own devices fast)
:global FZTotalDown "10M"
:global FZTotalUp "3M"
# Time the daily allowance renews
:global FZResetTime "00:00"
# Log a device out after this long without traffic (stops the clock)
:global FZIdle "5m"

# ---- Daily data cap for ALL free devices together ----------------
# On Starlink, MB per day (0 = no cap). When it is used up, guests see
# "used up today's data" until FZResetTime
:global FZPoolMB 0
# On MTN, MB per day (0 = no cap). When it is used up, guests pause while
# on MTN and are back as soon as Starlink is
:global FZBackupPoolMB 1024

# ---- When Starlink drops -----------------------------------------
# "never"  = guests use Starlink only. They pause during drops and, after
#            FZGraceSec, see "short break" until Starlink is back
# "short"  = guests ride MTN for up to FZGraceSec, then see "short break"
# "always" = guests stay online on MTN; after FZGraceSec the backup
#            limits below apply until Starlink is back
:global FZBackup "short"
:global FZGraceSec 60
# Backup limits (only with "always")
:global FZBackupMB 50
:global FZBackupDown "512k"
:global FZBackupUp "256k"
:global FZBackupTotalDown "2M"
:global FZBackupTotalUp "1M"

# ---- VPN for guest traffic ---------------------------------------
# "off"    = guests go straight out
# "shield" = guests follow the LAN VPN shield (in the VPN when the LAN is)
# "lan"    = guests always use the LAN's VPN tunnel
# "own"    = guests always use their own tunnel, made from the WG-Profiles
#            profile named in FZWGProfile (must not be the LAN's profile)
# While a tunnel is paused, guests go straight out.
:global FZVPN "off"
:global FZWGProfile ""
:global FZWGIf "wg-guest"

# ---- Guest network (only change if it clashes with your LAN) ------
:global FZGateway "10.77.0.1"
:global FZNetwork "10.77.0.0/23"
:global FZPool "10.77.0.10-10.77.1.250"
:global FZLease "15m"
```

### A.12 FZ-Apply

Policies: `read, write, policy, test, sensitive`

```routeros
# FZ-Apply: builds or updates the free WiFi from FreeWiFi-Settings.
# Safe to run any time. Guests may be logged out for a moment.
/system script run FreeWiFi-Settings
:global FZEnabled; :global FZHours; :global FZBrand; :global FZSSID; :global FZWiFiPass; :global FZRadios
:global FZLogin; :global FZDailyTime; :global FZDailyMB; :global FZSpeedDown; :global FZSpeedUp
:global FZTotalDown; :global FZTotalUp; :global FZResetTime; :global FZIdle; :global FZBackup; :global FZGraceSec
:global FZPoolMB; :global FZBackupPoolMB; :global FZBackupMB; :global FZBackupDown; :global FZBackupUp; :global FZBackupTotalDown; :global FZBackupTotalUp
:global FZVPN; :global FZWGProfile; :global FZWGIf; :global FZGateway; :global FZNetwork; :global FZPool; :global FZLease
:global FOWGIf; :global FOMSS
:global FZDriver; :global FZMode; :global FZBusy; :global FZDown; :global FZAddUser

# 0. Check the settings before touching anything
:if ([:len [/system script find name="FO-Apply"]] = 0) do={ :error "FZ-Apply: install the FO v2 failover first" }
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }
:foreach pair in={{"FZEnabled";$FZEnabled;"yes,no"};{"FZLogin";$FZLogin;"auto,click"};{"FZBackup";$FZBackup;"never,short,always"};{"FZVPN";$FZVPN;"off,shield,lan,own"}} do={
  :if ([:typeof [:find [:toarray ($pair->2)] ($pair->1)]] != "num") do={ :error ("FZ-Apply: " . ($pair->0) . " must be one of " . ($pair->2)) }
}
:foreach v in={$FZBrand;$FZSSID;$FZWiFiPass;$FZHours;$FZRadios;$FZWGProfile} do={
  :foreach c in={"\"";"\\";"\$";"<";">"} do={
    :if ([:typeof [:find $v $c]] = "num") do={ :error ("FZ-Apply: remove the character " . $c . " from \"" . $v . "\"") }
  }
}
:if ([:typeof [:tonum $FZPoolMB]] != "num" || [:typeof [:tonum $FZBackupPoolMB]] != "num") do={ :error "FZ-Apply: FZPoolMB and FZBackupPoolMB must be numbers (0 = no cap)" }
:if ($FZWiFiPass != "" && [:len $FZWiFiPass] < 8) do={ :error "FZ-Apply: FZWiFiPass needs 8 or more characters (or \"\" for open WiFi)" }
:if ($FZHours != "always") do={
  :local d [:find $FZHours "-"]
  :if ([:typeof $d] != "num") do={ :error "FZ-Apply: FZHours must be \"always\" or like \"06:00-23:00\"" }
  :local a [:totime ([:pick $FZHours 0 $d] . ":00")]
  :local b [:totime ([:pick $FZHours ($d + 1) [:len $FZHours]] . ":00")]
  :if ([:typeof $a] != "time" || [:typeof $b] != "time") do={ :error "FZ-Apply: FZHours must be \"always\" or like \"06:00-23:00\"" }
}
:local slash [:find $FZNetwork "/"]
:if ([:typeof $slash] != "num") do={ :error "FZ-Apply: FZNetwork must look like 10.77.0.0/23" }
:local prefix [:pick $FZNetwork ($slash + 1) [:len $FZNetwork]]
:if ($FZVPN = "own") do={
  :if ([:len [/system script find name="WG-Profiles"]] = 0) do={ :error "FZ-Apply: WG-Profiles is missing" }
  /system script run WG-Profiles
  :global WGProfiles; :global WGActive
  :if ($FZWGProfile = "" || [:typeof ($WGProfiles->$FZWGProfile)] != "array") do={ :error ("FZ-Apply: FZVPN is \"own\" but there is no WG-Profiles profile called '" . $FZWGProfile . "'") }
  :if ($FZWGProfile = $WGActive) do={ :error "FZ-Apply: FZWGProfile is the LAN's profile. Use another profile (another key), or set FZVPN \"lan\"" }
  :if ($FZWGIf = $FOWGIf) do={ :error "FZ-Apply: FZWGIf must differ from the LAN tunnel name" }
}
:log warning "FZ-Apply: started"

# Pause the 1s loop while we rebuild
:set FZBusy true
/system scheduler disable [find name="FZ-Tick"]

# 1. Guest bridge, address, pool and DHCP
:if ([:len [/interface bridge find name="fz-bridge"]] = 0) do={
  /interface bridge add name=fz-bridge protocol-mode=none comment="FZ"
}
/ip address remove [find comment="FZ"]
/ip address add address=($FZGateway . "/" . $prefix) interface=fz-bridge comment="FZ"
:if ([:len [/ip pool find name="fz-pool"]] = 0) do={
  /ip pool add name=fz-pool ranges=$FZPool comment="FZ"
} else={
  /ip pool set [find name="fz-pool"] ranges=$FZPool
}
:local lease ":if ([:tostr \$leaseBound] = \"1\") do={ :global FZAddUser; :if ([:typeof \$FZAddUser] != \"nothing\") do={ \$FZAddUser [:tostr \$leaseActMAC] } }"
/ip dhcp-server remove [find name="fz-dhcp"]
/ip dhcp-server add name=fz-dhcp interface=fz-bridge address-pool=fz-pool lease-time=$FZLease lease-script=$lease comment="FZ"
/ip dhcp-server network remove [find comment="FZ"]
/ip dhcp-server network add address=$FZNetwork gateway=$FZGateway dns-server=$FZGateway comment="FZ"

# Guests can never talk to each other through the bridge
/interface bridge filter remove [find comment="FZ"]
/interface bridge filter add chain=forward in-bridge=fz-bridge action=drop comment="FZ"

# 2. Guest WiFi (virtual APs on each radio). Works with the "wifi" and the
#    older "wireless" driver; the commands are parsed at run time so a
#    missing driver is not an error.
:local run do={ :local f [:parse $1]; :return [$f] }
:local drv ""
:do { :if ([$run (":return [:len [/interface wifi find]]")] > 0) do={ :set drv "wifi" } } on-error={}
:if ($drv = "") do={ :do { :if ([$run (":return [:len [/interface wireless find]]")] > 0) do={ :set drv "wireless" } } on-error={} }
:set FZDriver $drv
:local radios [:toarray ""]
:if ($FZRadios = "auto") do={
  :local cand {"wifi1";"wifi2";"wifi3"}
  :if ($drv = "wireless") do={ :set cand {"wlan1";"wlan2";"wlan3"} }
  :foreach r in=$cand do={ :if ([:len [/interface find name=$r]] > 0) do={ :set radios ($radios, $r) } }
} else={
  :set radios [:toarray $FZRadios]
}
:if ($drv = "wifi") do={
  $run ("/interface wifi remove [find comment=\"FZ\"]")
  :local sec "security.authentication-types=\"\""
  :if ($FZWiFiPass != "") do={ :set sec ("security.authentication-types=wpa2-psk security.passphrase=\"" . $FZWiFiPass . "\"") }
  :foreach r in=$radios do={
    $run ("/interface wifi add name=\"fz-" . $r . "\" master-interface=\"" . $r . "\" configuration.mode=ap configuration.ssid=\"" . $FZSSID . "\" datapath.bridge=fz-bridge datapath.client-isolation=yes " . $sec . " disabled=yes comment=\"FZ\"")
  }
}
:if ($drv = "wireless") do={
  /interface bridge port remove [find comment="FZ"]
  $run ("/interface wireless remove [find comment=\"FZ\"]")
  $run ("/interface wireless security-profiles remove [find name=\"fz-sec\"]")
  :if ($FZWiFiPass = "") do={
    $run ("/interface wireless security-profiles add name=fz-sec mode=none")
  } else={
    $run ("/interface wireless security-profiles add name=fz-sec mode=dynamic-keys authentication-types=wpa2-psk wpa2-pre-shared-key=\"" . $FZWiFiPass . "\"")
  }
  :foreach r in=$radios do={
    $run ("/interface wireless add name=\"fz-" . $r . "\" master-interface=\"" . $r . "\" mode=ap-bridge ssid=\"" . $FZSSID . "\" security-profile=fz-sec default-forwarding=no disabled=yes comment=\"FZ\"")
    /interface bridge port add bridge=fz-bridge interface=("fz-" . $r) comment="FZ"
  }
}
:if ($drv = "") do={ :log warning "FZ-Apply: no WiFi driver found. Plug an access point into a port and add it to fz-bridge" }

# 3. Address lists
/ip firewall address-list remove [find list="FZ-Net"]
/ip firewall address-list add list="FZ-Net" address=$FZNetwork comment="FZ"
/ip firewall address-list remove [find list="FZ-Block"]
:foreach n in={"10.0.0.0/8";"172.16.0.0/12";"192.168.0.0/16";"100.64.0.0/10";"169.254.0.0/16";"224.0.0.0/4";"240.0.0.0/4"} do={
  /ip firewall address-list add list="FZ-Block" address=$n comment="FZ"
}

# 4. Firewall. Guests reach the router only for DHCP, DNS and the login page,
#    and the internet only (no LAN, no VPN networks, no modem admin pages).
/ip firewall filter remove [find comment~"^FZ-"]
# The hotspot moves guest DNS to its own port 64872 (UDP and TCP). Allow it here
# too: its own allow rules can end up below ours after it restarts.
:local anchor [:pick [/ip firewall filter find dynamic=no] 0]
:local rules { \
  {"input";"in-interface=fz-bridge connection-state=established,related action=accept";"FZ-In"}; \
  {"input";"in-interface=fz-bridge protocol=udp dst-port=67 action=accept";"FZ-In"}; \
  {"input";"in-interface=fz-bridge protocol=udp dst-port=53,64872 action=accept";"FZ-In"}; \
  {"input";"in-interface=fz-bridge protocol=tcp dst-port=53,64872-64875 action=accept";"FZ-In"}; \
  {"input";"in-interface=fz-bridge action=drop";"FZ-In"}; \
  {"forward";"in-interface=fz-bridge dst-address-list=FZ-Block action=drop";"FZ-Fwd"}; \
  {"forward";"out-interface=fz-bridge connection-state=new action=drop";"FZ-Fwd"}; \
  {"forward";"in-interface=fz-bridge action=drop disabled=yes";"FZ-Hold"} \
}
:foreach r in=$rules do={
  :local cmd ("/ip firewall filter add chain=" . ($r->0) . " " . ($r->1) . " comment=\"" . ($r->2) . "\"")
  :if ([:typeof $anchor] = "id") do={ :set cmd ($cmd . " place-before=" . $anchor) }
  $run $cmd
}
:do {
  /ipv6 firewall filter remove [find comment="FZ-In"]
  :local a6 [:pick [/ipv6 firewall filter find dynamic=no] 0]
  :foreach ch in={"input";"forward"} do={
    :local cmd ("/ipv6 firewall filter add chain=" . $ch . " in-interface=fz-bridge action=drop comment=\"FZ-In\"")
    :if ([:typeof $a6] = "id") do={ :set cmd ($cmd . " place-before=" . $a6) }
    $run $cmd
  }
} on-error={ :log warning "FZ-Apply: could not add IPv6 guest rules" }

# Layer-2 admin tools (MAC Winbox, MAC Telnet, neighbour discovery) only on
# the LAN list. Only changed if they are open to "all" and a LAN list exists.
:if ([:len [/interface list member find list="LAN"]] > 0) do={
  :if ([/tool mac-server get allowed-interface-list] = "all") do={ /tool mac-server set allowed-interface-list=LAN }
  :if ([/tool mac-server mac-winbox get allowed-interface-list] = "all") do={ /tool mac-server mac-winbox set allowed-interface-list=LAN }
  :if ([/ip neighbor discovery-settings get discover-interface-list] = "all") do={ /ip neighbor discovery-settings set discover-interface-list=LAN }
  /interface list member remove [find list="LAN" interface="fz-bridge"]
} else={
  :log warning "FZ-Apply: no LAN interface list, so MAC Winbox / neighbour discovery were not limited. Limit them by hand"
}

# 5. Speed: one parent queue for all guests; hotspot adds one child per device.
#    The hotspot's own catch-all queue (install-hotspot-queue) stays off below,
#    because it would match first and bypass these limits.
#    fq-codel keeps delay low when a guest fills their limit (fair per flow).
:if ([:len [/queue type find name="FZ-fq"]] = 0) do={ /queue type add name=FZ-fq kind=fq-codel }
/queue simple remove [find name="FZ-Guests"]
:local q "/queue simple add name=FZ-Guests target=fz-bridge max-limit=1M/1M queue=FZ-fq/FZ-fq comment=\"FZ\""
:local q1 [:pick [/queue simple find dynamic=no] 0]
:if ([:typeof $q1] = "id") do={ :set q ($q . " place-before=" . $q1) }
$run $q

# 6. Hotspot (login by MAC and/or button, limits per MAC)
:local dir "fz"
:if ([:len [/file find name="flash" type="directory"]] > 0) do={ :set dir "flash/fz" }
:local by "mac-cookie,cookie,http-pap"
:if ($FZLogin = "auto") do={ :set by ("mac," . $by) }
:if ([:len [/ip hotspot user profile find name="FZ-Free"]] = 0) do={ /ip hotspot user profile add name=FZ-Free }
/ip hotspot user profile set [find name="FZ-Free"] shared-users=1 idle-timeout=$FZIdle keepalive-timeout=2m \
  status-autorefresh=1m add-mac-cookie=yes mac-cookie-timeout=1d transparent-proxy=no \
  rate-limit=($FZSpeedUp . "/" . $FZSpeedDown) parent-queue=FZ-Guests queue-type=FZ-fq
:if ([:len [/ip hotspot profile find name="FZ"]] = 0) do={ /ip hotspot profile add name=FZ }
/ip hotspot profile set [find name="FZ"] hotspot-address=$FZGateway dns-name="" html-directory=$dir \
  login-by=$by mac-auth-mode=mac-as-username-and-password http-cookie-lifetime=1d use-radius=no \
  install-hotspot-queue=no
:if ([:len [/ip hotspot find name="FZ"]] = 0) do={
  /ip hotspot add name=FZ interface=fz-bridge profile=FZ address-pool=none addresses-per-mac=1 idle-timeout=5m disabled=no
} else={
  /ip hotspot set [find name="FZ"] interface=fz-bridge profile=FZ address-pool=none addresses-per-mac=1 idle-timeout=5m disabled=no
}
# Pages: start from RouterOS defaults once, FZ-Page then writes its own
:if ([:len [/file find name=($dir . "/login.html")]] = 0) do={
  :do { /ip hotspot reset-html FZ } on-error={}
  :delay 1s
  :if ([:len [/file find name=$dir]] = 0) do={ :do { /file add type=directory name=$dir } on-error={} }
}
# Existing guests get the new limits at their next login
/ip hotspot user set [find comment="FZ-Auto"] limit-uptime=$FZDailyTime limit-bytes-total=([:tonum $FZDailyMB] * 1048576)

# Counters for the guests' daily data caps (kept, so the counts carry on)
:if ([:len [/ip firewall mangle find comment="FZ-Count-Up"]] = 0) do={
  /ip firewall mangle add chain=forward in-interface=fz-bridge action=passthrough comment="FZ-Count-Up"
}
:if ([:len [/ip firewall mangle find comment="FZ-Count-Down"]] = 0) do={
  /ip firewall mangle add chain=forward out-interface=fz-bridge action=passthrough comment="FZ-Count-Down"
}

# 7. Guest VPN
/ip firewall mangle remove [find comment="FZ-VPN"]
/ip firewall mangle remove [find comment="FZ-MSS"]
/ip firewall nat remove [find comment="FZ-VPN-NAT"]
/ip route remove [find comment="FZ-VPN-Default"]
:local table "VPN"
:if ($FZVPN = "own") do={
  :global WGProfiles
  :local p ($WGProfiles->$FZWGProfile)
  :local mtu ($p->"mtu")
  :if ([:typeof $mtu] = "nothing") do={ :set mtu 1280 }
  :local psk ($p->"psk")
  :if ([:typeof $psk] = "nothing") do={ :set psk "" }
  :local wg $FZWGIf
  :if ([:len [/interface wireguard find name=$wg]] = 0) do={ /interface wireguard add name=$wg comment="FZ-WG" }
  /interface wireguard set [find name=$wg] private-key=($p->"priv") mtu=$mtu
  /interface wireguard peers remove [find interface=$wg]
  /interface wireguard peers add interface=$wg public-key=($p->"pub") endpoint-address=($p->"host") \
    endpoint-port=($p->"port") allowed-address=0.0.0.0/0 persistent-keepalive=25s comment=("FZ-WG " . $FZWGProfile)
  :if ($psk != "") do={ /interface wireguard peers set [find interface=$wg] preshared-key=$psk }
  /ip address remove [find interface=$wg]
  /ip address add address=($p->"addr") interface=$wg comment=("FZ-WG " . $FZWGProfile)
  :if ([:len [/routing table find name="FZ-VPN"]] = 0) do={ /routing table add name=FZ-VPN fib }
  /ip route add dst-address=0.0.0.0/0 gateway=$wg routing-table=FZ-VPN comment="FZ-VPN-Default"
  /ip firewall nat add chain=srcnat out-interface=$wg action=masquerade comment="FZ-VPN-NAT"
  :local mssRange (($FOMSS + 1) . "-65535")
  /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn out-interface=$wg tcp-mss=$mssRange action=change-mss new-mss=$FOMSS passthrough=yes comment="FZ-MSS"
  /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn in-interface=$wg tcp-mss=$mssRange action=change-mss new-mss=$FOMSS passthrough=yes comment="FZ-MSS"
  :set table "FZ-VPN"
} else={
  /interface wireguard remove [find comment="FZ-WG"]
}
:if ($FZVPN != "off") do={
  /ip firewall mangle add chain=prerouting in-interface=fz-bridge dst-address-list=!FZ-Block hotspot=auth \
    action=mark-routing new-routing-mark=$table passthrough=yes disabled=yes comment="FZ-VPN"
}

# 8. Clock: opening hours and the daily renewal need the right time
:if ($FZHours != "always") do={
  :do {
    :if ([/system ntp client get enabled] = false) do={
      /system ntp client set enabled=yes servers=time.cloudflare.com,pool.ntp.org
      :log warning "FZ-Apply: NTP client switched on (needed for opening hours)"
    }
  } on-error={ :log warning "FZ-Apply: could not check the NTP client. Make sure the clock is right" }
}

# 9. Schedulers
:if ([:len [/system scheduler find name="FZ-Reset"]] = 0) do={
  /system scheduler add name="FZ-Reset" start-date=[/system clock get date] start-time=($FZResetTime . ":00") interval=1d on-event="FZ-Reset" policy=read,write,policy,test
} else={
  /system scheduler set [find name="FZ-Reset"] start-time=($FZResetTime . ":00")
}
:if ([:len [/system scheduler find name="FZ-Tick"]] = 0) do={
  /system scheduler add name="FZ-Tick" start-date=[/system clock get date] start-time=[/system clock get time] interval=1s on-event="FZ-Tick" policy=read,write,policy,test disabled=yes
}

# 10. Start fresh: the next tick sets queues, users, WiFi and pages
/system script environment remove [find name="FZAddUser"]
:set FZDown 0
:set FZMode "apply"
:set FZBusy false
/system scheduler enable [find name="FZ-Tick"]
:log warning ("FZ-Apply: done. enabled=" . $FZEnabled . " hours=" . $FZHours . " login=" . $FZLogin . " backup=" . $FZBackup . " caps=" . $FZPoolMB . "/" . $FZBackupPoolMB . "MB vpn=" . $FZVPN . " radios=" . [:tostr $radios])
```

### A.13 FZ-Tick

Policies: `read, write, policy, test`

```routeros
# FZ-Tick: runs every second. Works out what the free WiFi should be doing
# (off, closed, open, backup, offline, full), keeps the hold and VPN rules in line
# and creates a user for each new device. Changes are made by FZ-Mode.
:global FZEnabled; :global FZHours; :global FZBackup; :global FZGraceSec; :global FZVPN; :global FZWGIf; :global FOWGIf
:global FZMode; :global FZNext; :global FZBusy; :global FZDown; :global FZAddUser
:global FZPoolMB; :global FZBackupPoolMB; :global FZUsedSL; :global FZUsedMTN; :global FZLastBytes; :global FZSaveTick
:if ([:typeof $FZEnabled] = "nothing") do={ /system script run FreeWiFi-Settings }
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }
:if ([:typeof $FZDown] = "nothing") do={ :set FZDown 0 }
:if ([:typeof $FZBusy] = "nothing") do={ :set FZBusy false }
:if ([:typeof $FZPoolMB] = "nothing") do={ :set FZPoolMB 0 }
:if ([:typeof $FZBackupPoolMB] = "nothing") do={ :set FZBackupPoolMB 1024 }

# Guest data used today on each link, kept across reboots in the comment of
# the FZ-Reset scheduler ("date,starlink-bytes,mtn-bytes")
:if ([:typeof $FZUsedSL] = "nothing") do={
  :set FZUsedSL 0
  :set FZUsedMTN 0
  :set FZLastBytes -1
  :set FZSaveTick 0
  :do {
    :local c [:toarray [/system scheduler get [find name="FZ-Reset"] comment]]
    :if ([:len $c] = 3 && ($c->0) = [/system clock get date]) do={
      :set FZUsedSL [:tonum ($c->1)]
      :set FZUsedMTN [:tonum ($c->2)]
    }
  } on-error={}
}

# One function makes the user for a device (also used by the DHCP lease script)
:if ([:typeof $FZAddUser] = "nothing") do={
  :global FZAddUser do={
    :global FZDailyTime; :global FZDailyMB; :global FZBackupMB; :global FZMode
    :if ([:len [/ip hotspot user find name=$1]] = 0) do={
      :local mb $FZDailyMB
      :if ($FZMode = "backup") do={ :set mb $FZBackupMB }
      :local off true
      :if ($FZMode = "open" || $FZMode = "backup") do={ :set off false }
      /ip hotspot user add server=FZ name=$1 password=$1 mac-address=$1 profile=FZ-Free limit-uptime=$FZDailyTime limit-bytes-total=([:tonum $mb] * 1048576) disabled=$off comment="FZ-Auto"
    }
  }
}

# Nothing to do while FZ-Apply or FZ-Mode is working
:if ($FZBusy = false) do={

# Is the primary link down, and for how long?
:local rtOff false
:do { :set rtOff [/ip route get [:pick [/ip route find comment="FO-Starlink-Main"] 0] disabled] } on-error={}
:if ($rtOff) do={ :set FZDown ($FZDown + 1) } else={ :set FZDown 0 }
:local late ($FZDown >= [:tonum $FZGraceSec])

# Count guest traffic since the last tick and charge it to the link in use
:local tot 0
:do {
  :set tot ([/ip firewall mangle get [:pick [/ip firewall mangle find comment="FZ-Count-Up"] 0] bytes] + [/ip firewall mangle get [:pick [/ip firewall mangle find comment="FZ-Count-Down"] 0] bytes])
} on-error={}
:local delta ($tot - $FZLastBytes)
:if ($delta < 0) do={ :set delta $tot }
# First tick after a reboot or restore: only take the starting point
:if ($FZLastBytes < 0) do={ :set delta 0 }
:set FZLastBytes $tot
:if ($rtOff) do={ :set FZUsedMTN ($FZUsedMTN + $delta) } else={ :set FZUsedSL ($FZUsedSL + $delta) }
:set FZSaveTick ($FZSaveTick + 1)
:if ($FZSaveTick >= 600) do={
  :set FZSaveTick 0
  :do { /system scheduler set [find name="FZ-Reset"] comment=([/system clock get date] . "," . $FZUsedSL . "," . $FZUsedMTN) } on-error={}
}
:local slFull ([:tonum $FZPoolMB] > 0 && $FZUsedSL >= ([:tonum $FZPoolMB] * 1048576))
:local mtnFull ([:tonum $FZBackupPoolMB] > 0 && $FZUsedMTN >= ([:tonum $FZBackupPoolMB] * 1048576))

# Opening hours (closed until the clock is synced)
:local open true
:if ($FZHours != "always") do={
  :local d [:find $FZHours "-"]
  :local a [:totime ([:pick $FZHours 0 $d] . ":00")]
  :local b [:totime ([:pick $FZHours ($d + 1) [:len $FZHours]] . ":00")]
  :local t [:totime [/system clock get time]]
  :if ($a < $b) do={ :set open ($t >= $a && $t < $b) } else={ :set open ($t >= $a || $t < $b) }
  :do { :if ([/system ntp client get status] != "synchronized") do={ :set open false } } on-error={}
}

:local m "open"
:if ($rtOff && $late) do={ :if ($FZBackup = "always") do={ :set m "backup" } else={ :set m "offline" } }
:if ($rtOff && $mtnFull) do={ :set m "offline" }
:if (!$rtOff && $slFull) do={ :set m "full" }
:if (!$open) do={ :set m "closed" }
:if ($FZEnabled != "yes") do={ :set m "off" }

# Hold: no guest traffic leaves the router
:local hold ($m = "off" || $m = "closed" || $m = "offline" || $m = "full" || ($rtOff && $FZBackup = "never"))
:foreach r in=[/ip firewall filter find comment="FZ-Hold"] do={
  :if ([/ip firewall filter get $r disabled] = $hold) do={
    :if ($hold) do={ /ip firewall filter enable $r } else={ /ip firewall filter disable $r }
  }
}

# Guest VPN rule follows the chosen tunnel; a paused tunnel means direct
:local v false
:if ($FZVPN = "shield") do={ :set v ([:len [/ip firewall mangle find comment="FO-VPN-Shield" disabled=no]] > 0) }
:do {
  :if ($FZVPN = "lan") do={ :set v (![/interface wireguard get [find name=$FOWGIf] disabled]) }
  :if ($FZVPN = "own") do={ :set v (![/interface wireguard get [find name=$FZWGIf] disabled]) }
} on-error={ :set v false }
:foreach r in=[/ip firewall mangle find comment="FZ-VPN"] do={
  :if ([/ip firewall mangle get $r disabled] = $v) do={
    :if ($v) do={ /ip firewall mangle enable $r } else={ /ip firewall mangle disable $r }
  }
}

# State change: hand over to FZ-Mode
:if ($m != $FZMode) do={
  :set FZNext $m
  /system script run FZ-Mode
}

# New devices: make their user, then let the hotspot see them afresh so the
# MAC login happens at once
:if ($FZMode = "open" || $FZMode = "backup") do={
  :foreach h in=[/ip hotspot host find server="FZ" authorized=no] do={
    :local mac [:tostr [/ip hotspot host get $h mac-address]]
    :if ([:len [/ip hotspot user find name=$mac]] = 0) do={
      $FZAddUser $mac
      /ip hotspot host remove $h
    }
  }
}
}
```

### A.14 FZ-Mode

Policies: `read, write, policy, test`

```routeros
# FZ-Mode: moves the free WiFi from FZMode to FZNext. Run by FZ-Tick.
#   off     = guest WiFi switched off
#   closed  = outside opening hours (WiFi up, page says when it opens)
#   open    = normal free allowance
#   backup  = backup link with the backup limits
#   offline = primary link down too long, or the backup data cap is used up
#             (page says "short break")
#   full    = the guests' daily data cap on the primary link is used up
:global FZMode; :global FZNext; :global FZBusy; :global FZDriver
:global FZDailyMB; :global FZBackupMB; :global FZSpeedDown; :global FZSpeedUp; :global FZTotalDown; :global FZTotalUp
:global FZBackupDown; :global FZBackupUp; :global FZBackupTotalDown; :global FZBackupTotalUp
:local old $FZMode
:local new $FZNext
:set FZBusy true
:do {
  :local run do={ :local f [:parse $1]; :return [$f] }
  :local live ($new = "open" || $new = "backup")

  # Guest WiFi on or off
  :local wifiCmd "enable"
  :if ($new = "off") do={ :set wifiCmd "disable" }
  :if ($FZDriver = "wifi" || $FZDriver = "wireless") do={
    :do { $run ("/interface " . $FZDriver . " " . $wifiCmd . " [find comment=\"FZ\"]") } on-error={ :log warning "FZ: could not switch the guest WiFi" }
  }

  # Limits for the new state
  :local mb $FZDailyMB
  :local rate ($FZSpeedUp . "/" . $FZSpeedDown)
  :local total ($FZTotalUp . "/" . $FZTotalDown)
  :if ($new = "backup") do={
    :set mb $FZBackupMB
    :set rate ($FZBackupUp . "/" . $FZBackupDown)
    :set total ($FZBackupTotalUp . "/" . $FZBackupTotalDown)
  }
  /queue simple set [find name="FZ-Guests"] max-limit=$total
  /ip hotspot user profile set [find name="FZ-Free"] rate-limit=$rate

  # Users: switched off unless the WiFi is live, limits per state
  :if ($live) do={
    /ip hotspot user set [find comment="FZ-Auto"] limit-bytes-total=([:tonum $mb] * 1048576) disabled=no
  } else={
    /ip hotspot user disable [find comment="FZ-Auto"]
  }

  # Log everyone out so the new state applies (devices log back in by
  # themselves), and let the hotspot look at waiting devices again
  /ip hotspot active remove [find server="FZ"]
  :if ($live) do={ /ip hotspot host remove [find server="FZ" authorized=no] }

  :set FZMode $new
  /system script run FZ-Page
  :log warning ("FZ: free WiFi " . $old . " -> " . $new)
} on-error={
  :log error ("FZ-Mode: failed going " . $old . " -> " . $new . ", will retry")
}
:set FZBusy false
```

### A.15 FZ-Page

Policies: `read, write, policy, test`

```routeros
# FZ-Page: writes the guest pages into the hotspot folder. Run by FZ-Mode
# whenever the state changes. The page text lives in src/portal/ in the repo.
:global FZBrand; :global FZLogin; :global FZHours; :global FZResetTime; :global FZMode
:local brand $FZBrand
:local state $FZMode
:local login $FZLogin
:local hours $FZHours
:local reset $FZResetTime
:local dir [/ip hotspot profile get [find name="FZ"] html-directory]
:local put do={
  :local f [/file find name=$1]
  :if ([:len $f] > 0) do={ /file set $f contents=$2 } else={ /file add name=$1 contents=$2 }
}
:foreach p in={"login.html";"alogin.html";"status.html";"logout.html";"error.html";"redirect.html";"rlogin.html";"errors.txt"} do={
  :local c ""
  :if ($p = "login.html") do={ :set c ("<!DOCTYPE html>\n<html><head>\n<meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<meta http-equiv=\"pragma\" content=\"no-cache\"><meta http-equiv=\"expires\" content=\"-1\">\n<title>" . $brand . "</title>\n<style>\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spacing:-.01em}\nh1 b{color:#34d399}\np{color:#cbd5e1;margin:.75rem 0}\nsmall{display:block;color:#94a3b8;margin-top:1rem}\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\n</style>\n</head><body><main>\n<h1><b>&#9679;</b> " . $brand . "</h1>\n<p id=\"m\">Connecting&hellip;</p>\n<form name=\"f\" action=\"\$(link-login-only)\" method=\"post\">\n<input type=\"hidden\" name=\"username\" value=\"\$(mac)\">\n<input type=\"hidden\" name=\"password\" value=\"\$(mac)\">\n<input type=\"hidden\" name=\"dst\" value=\"\$(link-orig)\">\n<input type=\"hidden\" name=\"popup\" value=\"false\">\n<button id=\"b\" hidden>Connect free</button>\n</form>\n<small id=\"n\"></small>\n</main>\n<script>\nvar st=\"" . $state . "\",lm=\"" . $login . "\",hrs=\"" . $hours . "\",rst=\"" . $reset . "\",e=\"\$(error)\";\nvar m=document.getElementById(\"m\"),b=document.getElementById(\"b\"),n=document.getElementById(\"n\");\nfunction say(a,c){m.textContent=a;n.textContent=c||\"\"}\nfunction tries(k){try{if(k!=null)sessionStorage.fz=k;return +(sessionStorage.fz||0)}catch(x){return 9}}\nvar lim={FZ_TIME:\"You have used today's free time.\",FZ_DATA:\"You have used today's free data.\"};\nif(st==\"closed\")say(\"Free WiFi is closed right now.\",\"Open daily \"+hrs+\".\");\nelse if(st==\"offline\")say(\"Free WiFi is taking a short break.\",\"Please try again in a few minutes.\");\nelse if(st==\"full\")say(\"Free WiFi has used up today's data.\",\"It is back at \"+rst+\".\");\nelse if(st==\"off\")say(\"Free WiFi is not available right now.\");\nelse if(lim[e])say(lim[e],\"Your free allowance renews at \"+rst+\".\");\nelse if(e==\"FZ_BUSY\")say(\"This device is already connected.\");\nelse if(e&&tries()<3){tries(tries()+1);say(\"Connecting…\");setTimeout(function(){document.f.submit()},2500)}\nelse if(e){say(\"We could not connect you.\",\"Tap to try again.\");b.hidden=false;tries(0)}\nelse if(lm==\"auto\")document.f.submit();\nelse{say(\"Free internet. No sign-up needed.\");b.hidden=false}\n</script>\n</body></html>\n") }
  :if ($p = "alogin.html") do={ :set c ("<!DOCTYPE html>\n<html><head>\n<meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<meta http-equiv=\"pragma\" content=\"no-cache\"><meta http-equiv=\"expires\" content=\"-1\">\n<title>" . $brand . "</title>\n<style>\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spacing:-.01em}\nh1 b{color:#34d399}\np{color:#cbd5e1;margin:.75rem 0}\nsmall{display:block;color:#94a3b8;margin-top:1rem}\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\n</style>\n<meta http-equiv=\"refresh\" content=\"2; url=\$(link-redirect)\">\n</head><body><main>\n<h1><b>&#9679;</b> " . $brand . "</h1>\n<p>You're online. Enjoy!</p>\n<small>\$(if session-time-left)Time left today: \$(session-time-left)\$(endif)</small>\n</main>\n<script>try{sessionStorage.fz=0}catch(x){}</script>\n</body></html>\n") }
  :if ($p = "status.html") do={ :set c ("<!DOCTYPE html>\n<html><head>\n<meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<meta http-equiv=\"pragma\" content=\"no-cache\"><meta http-equiv=\"expires\" content=\"-1\">\n<title>" . $brand . "</title>\n<style>\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spacing:-.01em}\nh1 b{color:#34d399}\np{color:#cbd5e1;margin:.75rem 0}\nsmall{display:block;color:#94a3b8;margin-top:1rem}\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\n</style>\n<meta http-equiv=\"refresh\" content=\"60\">\n</head><body><main>\n<h1><b>&#9679;</b> " . $brand . "</h1>\n<p>You're online.</p>\n<p>\$(if session-time-left)Time left today: \$(session-time-left)<br>\$(endif)\$(if remain-bytes-total)Data left today: <span id=\"d\">\$(remain-bytes-total)</span>\$(endif)</p>\n<small>Your free allowance renews at " . $reset . ".</small>\n</main>\n<script>var d=document.getElementById(\"d\");if(d){var v=+d.textContent;if(v>=0)d.textContent=v>=1048576\?Math.floor(v/1048576)+\" MB\":Math.floor(v/1024)+\" KB\"}</script>\n</body></html>\n") }
  :if ($p = "logout.html") do={ :set c ("<!DOCTYPE html>\n<html><head>\n<meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<meta http-equiv=\"pragma\" content=\"no-cache\"><meta http-equiv=\"expires\" content=\"-1\">\n<title>" . $brand . "</title>\n<style>\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spacing:-.01em}\nh1 b{color:#34d399}\np{color:#cbd5e1;margin:.75rem 0}\nsmall{display:block;color:#94a3b8;margin-top:1rem}\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\n</style>\n</head><body><main>\n<h1><b>&#9679;</b> " . $brand . "</h1>\n<p>You're signed out. See you soon!</p>\n</main></body></html>\n") }
  :if ($p = "error.html") do={ :set c ("<!DOCTYPE html>\n<html><head>\n<meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<meta http-equiv=\"pragma\" content=\"no-cache\"><meta http-equiv=\"expires\" content=\"-1\">\n<title>" . $brand . "</title>\n<style>\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spacing:-.01em}\nh1 b{color:#34d399}\np{color:#cbd5e1;margin:.75rem 0}\nsmall{display:block;color:#94a3b8;margin-top:1rem}\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\n</style>\n</head><body><main>\n<h1><b>&#9679;</b> " . $brand . "</h1>\n<p>Something went wrong.</p>\n<small>Turn WiFi off and on again, then try once more.</small>\n</main></body></html>\n") }
  :if ($p = "redirect.html") do={ :set c ("<html><head><meta http-equiv=\"refresh\" content=\"0; url=\$(link-redirect)\"></head><body></body></html>\n") }
  :if ($p = "rlogin.html") do={ :set c ("<html><head><meta http-equiv=\"refresh\" content=\"0; url=\$(link-redirect)\"></head><body></body></html>\n") }
  :if ($p = "errors.txt") do={ :set c ("# Free WiFi: short codes, turned into friendly text by login.html\ninternal-error = FZ_ERROR\nconfig-error = FZ_ERROR\nnot-logged-in = FZ_ERROR\nippool-empty = FZ_ERROR\nshutting-down = FZ_ERROR\nuser-session-limit = FZ_BUSY\nlicense-session-limit = FZ_ERROR\nwrong-mac-username = FZ_USER\nchap-missing = FZ_ERROR\ninvalid-username = FZ_USER\ninvalid-mac = FZ_USER\nuptime-limit = FZ_TIME\ntraffic-limit = FZ_DATA\nradius-timeout = FZ_ERROR\nauth-in-progress = FZ_WAIT\nradius-reply = FZ_ERROR\n") }
  :do { $put ($dir . "/" . $p) $c } on-error={ :log error ("FZ-Page: could not write " . $dir . "/" . $p) }
}
```

### A.16 FZ-Reset

Policies: `read, write, policy, test`

```routeros
# FZ-Reset: runs daily at FZResetTime. Renews every device's allowance and
# forgets devices that are no longer around (keeps the user list short,
# also of phones that changed their random MAC).
:global FZMode; :global FZBusy; :global FZUsedSL; :global FZUsedMTN
# The guests' daily data caps start again
:set FZUsedSL 0
:set FZUsedMTN 0
/system scheduler set [find name="FZ-Reset"] comment=([/system clock get date] . ",0,0")
:local here [:toarray ""]
:foreach h in=[/ip hotspot host find server="FZ"] do={ :set here ($here, [:tostr [/ip hotspot host get $h mac-address]]) }
:local gone 0
:foreach u in=[/ip hotspot user find comment="FZ-Auto"] do={
  :if ([:typeof [:find $here [/ip hotspot user get $u name]]] != "num") do={
    /ip hotspot user remove $u
    :set gone ($gone + 1)
  }
}
/ip hotspot user reset-counters [find comment="FZ-Auto"]
/ip hotspot active remove [find server="FZ"]
:if ($FZMode = "open" || $FZMode = "backup") do={ /ip hotspot host remove [find server="FZ" authorized=no] }
:log warning ("FZ: daily allowance renewed, " . $gone . " old devices forgotten")
```

### A.17 FZ-Toggle

Policies: `read, write, policy, test`

```routeros
# FZ-Toggle: switches the free WiFi on or off and saves the choice in
# FreeWiFi-Settings (survives reboots). Takes effect within a second.
:global FZEnabled
/system script run FreeWiFi-Settings
:local now "yes"
:if ($FZEnabled = "yes") do={ :set now "no" }
:local key ":global FZEnabled \""
:local src [/system script get [find name="FreeWiFi-Settings"] source]
:local a [:find $src $key]
:if ([:typeof $a] != "num") do={ :error "FZ-Toggle: FZEnabled line not found in FreeWiFi-Settings" }
:local s ($a + [:len $key])
:local e [:find $src "\"" $s]
/system script set [find name="FreeWiFi-Settings"] source=([:pick $src 0 $s] . $now . [:pick $src $e [:len $src]])
:set FZEnabled $now
:if ($now = "yes") do={ :log warning "FZ: free WiFi switched ON" } else={ :log warning "FZ: free WiFi switched OFF" }
:put ("Free WiFi is now " . $now)
```

### A.18 FZ-Status

Policies: `read, write, policy, test`

```routeros
# FZ-Status: one-screen summary of the free WiFi. Prints in Terminal and
# writes to the Log (so it also works from WebFig "Run Script").
:global FZMode; :global FZEnabled; :global FZHours; :global FZLogin; :global FZBackup; :global FZGraceSec
:global FZVPN; :global FZWGProfile; :global FZDailyTime; :global FZDailyMB; :global FZSpeedDown; :global FZSpeedUp
:global FZTotalDown; :global FZTotalUp; :global FZBackupMB; :global FZBackupDown; :global FZBackupUp; :global FZDown
:global FZSSID; :global FZResetTime; :global FZPoolMB; :global FZBackupPoolMB; :global FZUsedSL; :global FZUsedMTN
:if ([:typeof $FZEnabled] = "nothing") do={ /system script run FreeWiFi-Settings }
:local out do={ :put $1; :log info ("FZ-Status: " . $1) }

:local vpnOn "no"
:if ([:len [/ip firewall mangle find comment="FZ-VPN" disabled=no]] > 0) do={ :set vpnOn "yes" }
:local hold "no"
:if ([:len [/ip firewall filter find comment="FZ-Hold" disabled=no]] > 0) do={ :set hold "yes" }
:local ntp "not checked"
:do { :set ntp [/system ntp client get status] } on-error={}
:local cap do={ :if ([:tonum $1] > 0) do={ :return ($1 . " MB") }; :return "no cap" }
:local usedSL ([:tonum $FZUsedSL] / 1048576)
:local usedMTN ([:tonum $FZUsedMTN] / 1048576)
:local vpn $FZVPN
:if ($FZVPN = "own") do={ :set vpn ("own (" . $FZWGProfile . ")") }

$out ("State           : " . $FZMode . "  (enabled " . $FZEnabled . ", hours " . $FZHours . ")")
$out ("WiFi name       : " . $FZSSID . "  (login " . $FZLogin . ")")
$out ("Devices online  : " . [:len [/ip hotspot active find server="FZ"]] . " of " . [:len [/ip hotspot host find server="FZ"]] . " connected")
$out ("Devices today   : " . [:len [/ip hotspot user find comment="FZ-Auto"]] . " (renews " . $FZResetTime . ")")
$out ("Free allowance  : " . $FZDailyTime . ", " . $FZDailyMB . " MB, " . $FZSpeedDown . "/" . $FZSpeedUp . " per device, " . $FZTotalDown . "/" . $FZTotalUp . " total")
$out ("When primary down: " . $FZBackup . " after " . $FZGraceSec . "s (down now " . $FZDown . "s)")
$out ("Backup allowance: " . $FZBackupMB . " MB, " . $FZBackupDown . "/" . $FZBackupUp . " per device")
$out ("Guests today    : Starlink " . $usedSL . " MB of " . [$cap $FZPoolMB] . ", MTN " . $usedMTN . " MB of " . [$cap $FZBackupPoolMB])
$out ("Guest VPN       : " . $vpn . ", in tunnel now " . $vpnOn)
$out ("Traffic held    : " . $hold)
$out ("Clock           : " . [/system clock get time] . " (NTP " . $ntp . ")")
```


## Appendix B: WG-Profiles template

```routeros
# ================================================================
#  WIREGUARD PROFILES (FO v2)
#  One :set line per VPN server. Copy the example line, remove the #,
#  give it a name and paste the values from your provider's .conf:
#    priv = [Interface] PrivateKey     addr = [Interface] Address (IPv4 only)
#    pub  = [Peer] PublicKey           host = Endpoint IP (before the :)
#    psk  = [Peer] PresharedKey or ""  port = Endpoint port (after the :)
#    mtu  = 1280
#  Switch server:  :global WGPick "name"; /system script run WG-Apply
# ================================================================
:global WGProfiles [:toarray ""]
:set ($WGProfiles->"current") {"priv"="PRIVATE_KEY";"pub"="SERVER_PUBLIC_KEY";"psk"="";"addr"="10.64.0.2/32";"host"="203.0.113.20";"port"=51820;"mtu"=1280}
#:set ($WGProfiles->"example") {"priv"="PRIVATE_KEY";"pub"="SERVER_PUBLIC_KEY";"psk"="";"addr"="10.2.0.2/32";"host"="203.0.113.10";"port"=51820;"mtu"=1280}

# Profile WG-Apply uses when no pick is given
:global WGActive "current"
```
