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
