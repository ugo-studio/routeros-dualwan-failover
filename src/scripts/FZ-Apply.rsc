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
