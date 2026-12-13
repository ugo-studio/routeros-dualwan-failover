# ================================================================
#  FZ v1 INSTALLER: free WiFi (freemium) add-on for FO v2
#  Needs the FO v2 failover (fo-install-v2.rsc) installed first.
#  Import:  /import file-name=fz-install.rsc
#  Safe to re-import: your FreeWiFi-Settings are kept.
# ================================================================
:if ([:len [/system script find name="FO-Apply"]] = 0) do={ :error "Install the FO v2 failover (fo-install-v2.rsc) first" }
:log warning "FZ v1: install started"

# 1. Program scripts (always replaced with this version)
/system script remove [find name="FZ-Apply"]
/system script add name="FZ-Apply" policy=read,write,policy,test,sensitive dont-require-permissions=no source="# FZ-Apply: builds or updates the free WiFi from FreeWiFi-Settings.\n\
    # Safe to run any time. Guests may be logged out for a moment.\n\
    /system script run FreeWiFi-Settings\n\
    :global FZEnabled; :global FZHours; :global FZBrand; :global FZSSID; :global FZWiFiPass; :global FZRadios\n\
    :global FZLogin; :global FZDailyTime; :global FZDailyMB; :global FZSpeedDown; :global FZSpeedUp\n\
    :global FZTotalDown; :global FZTotalUp; :global FZResetTime; :global FZIdle; :global FZBackup; :global FZGraceSec\n\
    :global FZPoolMB; :global FZBackupPoolMB; :global FZBackupMB; :global FZBackupDown; :global FZBackupUp; :global FZBackupTotalDown; :global FZBackupTotalUp\n\
    :global FZVPN; :global FZWGProfile; :global FZWGIf; :global FZGateway; :global FZNetwork; :global FZPool; :global FZLease\n\
    :global FOWGIf; :global FOMSS\n\
    :global FZDriver; :global FZMode; :global FZBusy; :global FZDown; :global FZAddUser\n\
    \n\
    # 0. Check the settings before touching anything\n\
    :if ([:len [/system script find name=\"FO-Apply\"]] = 0) do={ :error \"FZ-Apply: install the FO v2 failover first\" }\n\
    :if ([:typeof \$FOWGIf] = \"nothing\") do={ /system script run Starlink-Settings }\n\
    :foreach pair in={{\"FZEnabled\";\$FZEnabled;\"yes,no\"};{\"FZLogin\";\$FZLogin;\"auto,click\"};{\"FZBackup\";\$FZBackup;\"never,short,always\"};{\"FZVPN\";\$FZVPN;\"off,shield,lan,own\"}} do={\n\
      :if ([:typeof [:find [:toarray (\$pair->2)] (\$pair->1)]] != \"num\") do={ :error (\"FZ-Apply: \" . (\$pair->0) . \" must be one of \" . (\$pair->2)) }\n\
    }\n\
    :foreach v in={\$FZBrand;\$FZSSID;\$FZWiFiPass;\$FZHours;\$FZRadios;\$FZWGProfile} do={\n\
      :foreach c in={\"\\\"\";\"\\\\\";\"\\\$\";\"<\";\">\"} do={\n\
        :if ([:typeof [:find \$v \$c]] = \"num\") do={ :error (\"FZ-Apply: remove the character \" . \$c . \" from \\\"\" . \$v . \"\\\"\") }\n\
      }\n\
    }\n\
    :if ([:typeof [:tonum \$FZPoolMB]] != \"num\" || [:typeof [:tonum \$FZBackupPoolMB]] != \"num\") do={ :error \"FZ-Apply: FZPoolMB and FZBackupPoolMB must be numbers (0 = no cap)\" }\n\
    :if (\$FZWiFiPass != \"\" && [:len \$FZWiFiPass] < 8) do={ :error \"FZ-Apply: FZWiFiPass needs 8 or more characters (or \\\"\\\" for open WiFi)\" }\n\
    :if (\$FZHours != \"always\") do={\n\
      :local d [:find \$FZHours \"-\"]\n\
      :if ([:typeof \$d] != \"num\") do={ :error \"FZ-Apply: FZHours must be \\\"always\\\" or like \\\"06:00-23:00\\\"\" }\n\
      :local a [:totime ([:pick \$FZHours 0 \$d] . \":00\")]\n\
      :local b [:totime ([:pick \$FZHours (\$d + 1) [:len \$FZHours]] . \":00\")]\n\
      :if ([:typeof \$a] != \"time\" || [:typeof \$b] != \"time\") do={ :error \"FZ-Apply: FZHours must be \\\"always\\\" or like \\\"06:00-23:00\\\"\" }\n\
    }\n\
    :local slash [:find \$FZNetwork \"/\"]\n\
    :if ([:typeof \$slash] != \"num\") do={ :error \"FZ-Apply: FZNetwork must look like 10.77.0.0/23\" }\n\
    :local prefix [:pick \$FZNetwork (\$slash + 1) [:len \$FZNetwork]]\n\
    :if (\$FZVPN = \"own\") do={\n\
      :if ([:len [/system script find name=\"WG-Profiles\"]] = 0) do={ :error \"FZ-Apply: WG-Profiles is missing\" }\n\
      /system script run WG-Profiles\n\
      :global WGProfiles; :global WGActive\n\
      :if (\$FZWGProfile = \"\" || [:typeof (\$WGProfiles->\$FZWGProfile)] != \"array\") do={ :error (\"FZ-Apply: FZVPN is \\\"own\\\" but there is no WG-Profiles profile called '\" . \$FZWGProfile . \"'\") }\n\
      :if (\$FZWGProfile = \$WGActive) do={ :error \"FZ-Apply: FZWGProfile is the LAN's profile. Use another profile (another key), or set FZVPN \\\"lan\\\"\" }\n\
      :if (\$FZWGIf = \$FOWGIf) do={ :error \"FZ-Apply: FZWGIf must differ from the LAN tunnel name\" }\n\
    }\n\
    :log warning \"FZ-Apply: started\"\n\
    \n\
    # Pause the 1s loop while we rebuild\n\
    :set FZBusy true\n\
    /system scheduler disable [find name=\"FZ-Tick\"]\n\
    \n\
    # 1. Guest bridge, address, pool and DHCP\n\
    :if ([:len [/interface bridge find name=\"fz-bridge\"]] = 0) do={\n\
      /interface bridge add name=fz-bridge protocol-mode=none comment=\"FZ\"\n\
    }\n\
    /ip address remove [find comment=\"FZ\"]\n\
    /ip address add address=(\$FZGateway . \"/\" . \$prefix) interface=fz-bridge comment=\"FZ\"\n\
    :if ([:len [/ip pool find name=\"fz-pool\"]] = 0) do={\n\
      /ip pool add name=fz-pool ranges=\$FZPool comment=\"FZ\"\n\
    } else={\n\
      /ip pool set [find name=\"fz-pool\"] ranges=\$FZPool\n\
    }\n\
    :local lease \":if ([:tostr \\\$leaseBound] = \\\"1\\\") do={ :global FZAddUser; :if ([:typeof \\\$FZAddUser] != \\\"nothing\\\") do={ \\\$FZAddUser [:tostr \\\$leaseActMAC] } }\"\n\
    /ip dhcp-server remove [find name=\"fz-dhcp\"]\n\
    /ip dhcp-server add name=fz-dhcp interface=fz-bridge address-pool=fz-pool lease-time=\$FZLease lease-script=\$lease comment=\"FZ\"\n\
    /ip dhcp-server network remove [find comment=\"FZ\"]\n\
    /ip dhcp-server network add address=\$FZNetwork gateway=\$FZGateway dns-server=\$FZGateway comment=\"FZ\"\n\
    \n\
    # Guests can never talk to each other through the bridge\n\
    /interface bridge filter remove [find comment=\"FZ\"]\n\
    /interface bridge filter add chain=forward in-bridge=fz-bridge action=drop comment=\"FZ\"\n\
    \n\
    # 2. Guest WiFi (virtual APs on each radio). Works with the \"wifi\" and the\n\
    #    older \"wireless\" driver; the commands are parsed at run time so a\n\
    #    missing driver is not an error.\n\
    :local run do={ :local f [:parse \$1]; :return [\$f] }\n\
    :local drv \"\"\n\
    :do { :if ([\$run (\":return [:len [/interface wifi find]]\")] > 0) do={ :set drv \"wifi\" } } on-error={}\n\
    :if (\$drv = \"\") do={ :do { :if ([\$run (\":return [:len [/interface wireless find]]\")] > 0) do={ :set drv \"wireless\" } } on-error={} }\n\
    :set FZDriver \$drv\n\
    :local radios [:toarray \"\"]\n\
    :if (\$FZRadios = \"auto\") do={\n\
      :local cand {\"wifi1\";\"wifi2\";\"wifi3\"}\n\
      :if (\$drv = \"wireless\") do={ :set cand {\"wlan1\";\"wlan2\";\"wlan3\"} }\n\
      :foreach r in=\$cand do={ :if ([:len [/interface find name=\$r]] > 0) do={ :set radios (\$radios, \$r) } }\n\
    } else={\n\
      :set radios [:toarray \$FZRadios]\n\
    }\n\
    :if (\$drv = \"wifi\") do={\n\
      \$run (\"/interface wifi remove [find comment=\\\"FZ\\\"]\")\n\
      :local sec \"security.authentication-types=\\\"\\\"\"\n\
      :if (\$FZWiFiPass != \"\") do={ :set sec (\"security.authentication-types=wpa2-psk security.passphrase=\\\"\" . \$FZWiFiPass . \"\\\"\") }\n\
      :foreach r in=\$radios do={\n\
        \$run (\"/interface wifi add name=\\\"fz-\" . \$r . \"\\\" master-interface=\\\"\" . \$r . \"\\\" configuration.mode=ap configuration.ssid=\\\"\" . \$FZSSID . \"\\\" datapath.bridge=fz-bridge datapath.client-isolation=y\
    es \" . \$sec . \" disabled=yes comment=\\\"FZ\\\"\")\n\
      }\n\
    }\n\
    :if (\$drv = \"wireless\") do={\n\
      /interface bridge port remove [find comment=\"FZ\"]\n\
      \$run (\"/interface wireless remove [find comment=\\\"FZ\\\"]\")\n\
      \$run (\"/interface wireless security-profiles remove [find name=\\\"fz-sec\\\"]\")\n\
      :if (\$FZWiFiPass = \"\") do={\n\
        \$run (\"/interface wireless security-profiles add name=fz-sec mode=none\")\n\
      } else={\n\
        \$run (\"/interface wireless security-profiles add name=fz-sec mode=dynamic-keys authentication-types=wpa2-psk wpa2-pre-shared-key=\\\"\" . \$FZWiFiPass . \"\\\"\")\n\
      }\n\
      :foreach r in=\$radios do={\n\
        \$run (\"/interface wireless add name=\\\"fz-\" . \$r . \"\\\" master-interface=\\\"\" . \$r . \"\\\" mode=ap-bridge ssid=\\\"\" . \$FZSSID . \"\\\" security-profile=fz-sec default-forwarding=no disabled=yes comment=\\\"F\
    Z\\\"\")\n\
        /interface bridge port add bridge=fz-bridge interface=(\"fz-\" . \$r) comment=\"FZ\"\n\
      }\n\
    }\n\
    :if (\$drv = \"\") do={ :log warning \"FZ-Apply: no WiFi driver found. Plug an access point into a port and add it to fz-bridge\" }\n\
    \n\
    # 3. Address lists\n\
    /ip firewall address-list remove [find list=\"FZ-Net\"]\n\
    /ip firewall address-list add list=\"FZ-Net\" address=\$FZNetwork comment=\"FZ\"\n\
    /ip firewall address-list remove [find list=\"FZ-Block\"]\n\
    :foreach n in={\"10.0.0.0/8\";\"172.16.0.0/12\";\"192.168.0.0/16\";\"100.64.0.0/10\";\"169.254.0.0/16\";\"224.0.0.0/4\";\"240.0.0.0/4\"} do={\n\
      /ip firewall address-list add list=\"FZ-Block\" address=\$n comment=\"FZ\"\n\
    }\n\
    \n\
    # 4. Firewall. Guests reach the router only for DHCP, DNS and the login page,\n\
    #    and the internet only (no LAN, no VPN networks, no modem admin pages).\n\
    /ip firewall filter remove [find comment~\"^FZ-\"]\n\
    # The hotspot moves guest DNS to its own port 64872 (UDP and TCP). Allow it here\n\
    # too: its own allow rules can end up below ours after it restarts.\n\
    :local anchor [:pick [/ip firewall filter find dynamic=no] 0]\n\
    :local rules { {\"input\";\"in-interface=fz-bridge connection-state=established,related action=accept\";\"FZ-In\"}; {\"input\";\"in-interface=fz-bridge protocol=udp dst-port=67 action=accept\";\"FZ-In\"}; {\"input\
    \";\"in-interface=fz-bridge protocol=udp dst-port=53,64872 action=accept\";\"FZ-In\"}; {\"input\";\"in-interface=fz-bridge protocol=tcp dst-port=53,64872-64875 action=accept\";\"FZ-In\"}; {\"input\";\"in-interface=\
    fz-bridge action=drop\";\"FZ-In\"}; {\"forward\";\"in-interface=fz-bridge dst-address-list=FZ-Block action=drop\";\"FZ-Fwd\"}; {\"forward\";\"out-interface=fz-bridge connection-state=new action=drop\";\"FZ-Fwd\"}; {\
    \"forward\";\"in-interface=fz-bridge action=drop disabled=yes\";\"FZ-Hold\"} }\n\
    :foreach r in=\$rules do={\n\
      :local cmd (\"/ip firewall filter add chain=\" . (\$r->0) . \" \" . (\$r->1) . \" comment=\\\"\" . (\$r->2) . \"\\\"\")\n\
      :if ([:typeof \$anchor] = \"id\") do={ :set cmd (\$cmd . \" place-before=\" . \$anchor) }\n\
      \$run \$cmd\n\
    }\n\
    :do {\n\
      /ipv6 firewall filter remove [find comment=\"FZ-In\"]\n\
      :local a6 [:pick [/ipv6 firewall filter find dynamic=no] 0]\n\
      :foreach ch in={\"input\";\"forward\"} do={\n\
        :local cmd (\"/ipv6 firewall filter add chain=\" . \$ch . \" in-interface=fz-bridge action=drop comment=\\\"FZ-In\\\"\")\n\
        :if ([:typeof \$a6] = \"id\") do={ :set cmd (\$cmd . \" place-before=\" . \$a6) }\n\
        \$run \$cmd\n\
      }\n\
    } on-error={ :log warning \"FZ-Apply: could not add IPv6 guest rules\" }\n\
    \n\
    # Layer-2 admin tools (MAC Winbox, MAC Telnet, neighbour discovery) only on\n\
    # the LAN list. Only changed if they are open to \"all\" and a LAN list exists.\n\
    :if ([:len [/interface list member find list=\"LAN\"]] > 0) do={\n\
      :if ([/tool mac-server get allowed-interface-list] = \"all\") do={ /tool mac-server set allowed-interface-list=LAN }\n\
      :if ([/tool mac-server mac-winbox get allowed-interface-list] = \"all\") do={ /tool mac-server mac-winbox set allowed-interface-list=LAN }\n\
      :if ([/ip neighbor discovery-settings get discover-interface-list] = \"all\") do={ /ip neighbor discovery-settings set discover-interface-list=LAN }\n\
      /interface list member remove [find list=\"LAN\" interface=\"fz-bridge\"]\n\
    } else={\n\
      :log warning \"FZ-Apply: no LAN interface list, so MAC Winbox / neighbour discovery were not limited. Limit them by hand\"\n\
    }\n\
    \n\
    # 5. Speed: one parent queue for all guests; hotspot adds one child per device.\n\
    #    The hotspot's own catch-all queue (install-hotspot-queue) stays off below,\n\
    #    because it would match first and bypass these limits.\n\
    #    fq-codel keeps delay low when a guest fills their limit (fair per flow).\n\
    :if ([:len [/queue type find name=\"FZ-fq\"]] = 0) do={ /queue type add name=FZ-fq kind=fq-codel }\n\
    /queue simple remove [find name=\"FZ-Guests\"]\n\
    :local q \"/queue simple add name=FZ-Guests target=fz-bridge max-limit=1M/1M queue=FZ-fq/FZ-fq comment=\\\"FZ\\\"\"\n\
    :local q1 [:pick [/queue simple find dynamic=no] 0]\n\
    :if ([:typeof \$q1] = \"id\") do={ :set q (\$q . \" place-before=\" . \$q1) }\n\
    \$run \$q\n\
    \n\
    # 6. Hotspot (login by MAC and/or button, limits per MAC)\n\
    :local dir \"fz\"\n\
    :if ([:len [/file find name=\"flash\" type=\"directory\"]] > 0) do={ :set dir \"flash/fz\" }\n\
    :local by \"mac-cookie,cookie,http-pap\"\n\
    :if (\$FZLogin = \"auto\") do={ :set by (\"mac,\" . \$by) }\n\
    :if ([:len [/ip hotspot user profile find name=\"FZ-Free\"]] = 0) do={ /ip hotspot user profile add name=FZ-Free }\n\
    /ip hotspot user profile set [find name=\"FZ-Free\"] shared-users=1 idle-timeout=\$FZIdle keepalive-timeout=2m status-autorefresh=1m add-mac-cookie=yes mac-cookie-timeout=1d transparent-proxy=no rate-lim\
    it=(\$FZSpeedUp . \"/\" . \$FZSpeedDown) parent-queue=FZ-Guests queue-type=FZ-fq\n\
    :if ([:len [/ip hotspot profile find name=\"FZ\"]] = 0) do={ /ip hotspot profile add name=FZ }\n\
    /ip hotspot profile set [find name=\"FZ\"] hotspot-address=\$FZGateway dns-name=\"\" html-directory=\$dir login-by=\$by mac-auth-mode=mac-as-username-and-password http-cookie-lifetime=1d use-radius=no instal\
    l-hotspot-queue=no\n\
    :if ([:len [/ip hotspot find name=\"FZ\"]] = 0) do={\n\
      /ip hotspot add name=FZ interface=fz-bridge profile=FZ address-pool=none addresses-per-mac=1 idle-timeout=5m disabled=no\n\
    } else={\n\
      /ip hotspot set [find name=\"FZ\"] interface=fz-bridge profile=FZ address-pool=none addresses-per-mac=1 idle-timeout=5m disabled=no\n\
    }\n\
    # Pages: start from RouterOS defaults once, FZ-Page then writes its own\n\
    :if ([:len [/file find name=(\$dir . \"/login.html\")]] = 0) do={\n\
      :do { /ip hotspot reset-html FZ } on-error={}\n\
      :delay 1s\n\
      :if ([:len [/file find name=\$dir]] = 0) do={ :do { /file add type=directory name=\$dir } on-error={} }\n\
    }\n\
    # Existing guests get the new limits at their next login\n\
    /ip hotspot user set [find comment=\"FZ-Auto\"] limit-uptime=\$FZDailyTime limit-bytes-total=([:tonum \$FZDailyMB] * 1048576)\n\
    \n\
    # Counters for the guests' daily data caps (kept, so the counts carry on)\n\
    :if ([:len [/ip firewall mangle find comment=\"FZ-Count-Up\"]] = 0) do={\n\
      /ip firewall mangle add chain=forward in-interface=fz-bridge action=passthrough comment=\"FZ-Count-Up\"\n\
    }\n\
    :if ([:len [/ip firewall mangle find comment=\"FZ-Count-Down\"]] = 0) do={\n\
      /ip firewall mangle add chain=forward out-interface=fz-bridge action=passthrough comment=\"FZ-Count-Down\"\n\
    }\n\
    \n\
    # 7. Guest VPN\n\
    /ip firewall mangle remove [find comment=\"FZ-VPN\"]\n\
    /ip firewall mangle remove [find comment=\"FZ-MSS\"]\n\
    /ip firewall nat remove [find comment=\"FZ-VPN-NAT\"]\n\
    /ip route remove [find comment=\"FZ-VPN-Default\"]\n\
    :local table \"VPN\"\n\
    :if (\$FZVPN = \"own\") do={\n\
      :global WGProfiles\n\
      :local p (\$WGProfiles->\$FZWGProfile)\n\
      :local mtu (\$p->\"mtu\")\n\
      :if ([:typeof \$mtu] = \"nothing\") do={ :set mtu 1280 }\n\
      :local psk (\$p->\"psk\")\n\
      :if ([:typeof \$psk] = \"nothing\") do={ :set psk \"\" }\n\
      :local wg \$FZWGIf\n\
      :if ([:len [/interface wireguard find name=\$wg]] = 0) do={ /interface wireguard add name=\$wg comment=\"FZ-WG\" }\n\
      /interface wireguard set [find name=\$wg] private-key=(\$p->\"priv\") mtu=\$mtu\n\
      /interface wireguard peers remove [find interface=\$wg]\n\
      /interface wireguard peers add interface=\$wg public-key=(\$p->\"pub\") endpoint-address=(\$p->\"host\") endpoint-port=(\$p->\"port\") allowed-address=0.0.0.0/0 persistent-keepalive=25s comment=(\"FZ-WG \" . \$F\
    ZWGProfile)\n\
      :if (\$psk != \"\") do={ /interface wireguard peers set [find interface=\$wg] preshared-key=\$psk }\n\
      /ip address remove [find interface=\$wg]\n\
      /ip address add address=(\$p->\"addr\") interface=\$wg comment=(\"FZ-WG \" . \$FZWGProfile)\n\
      :if ([:len [/routing table find name=\"FZ-VPN\"]] = 0) do={ /routing table add name=FZ-VPN fib }\n\
      /ip route add dst-address=0.0.0.0/0 gateway=\$wg routing-table=FZ-VPN comment=\"FZ-VPN-Default\"\n\
      /ip firewall nat add chain=srcnat out-interface=\$wg action=masquerade comment=\"FZ-VPN-NAT\"\n\
      :local mssRange ((\$FOMSS + 1) . \"-65535\")\n\
      /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn out-interface=\$wg tcp-mss=\$mssRange action=change-mss new-mss=\$FOMSS passthrough=yes comment=\"FZ-MSS\"\n\
      /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn in-interface=\$wg tcp-mss=\$mssRange action=change-mss new-mss=\$FOMSS passthrough=yes comment=\"FZ-MSS\"\n\
      :set table \"FZ-VPN\"\n\
    } else={\n\
      /interface wireguard remove [find comment=\"FZ-WG\"]\n\
    }\n\
    :if (\$FZVPN != \"off\") do={\n\
      /ip firewall mangle add chain=prerouting in-interface=fz-bridge dst-address-list=!FZ-Block hotspot=auth action=mark-routing new-routing-mark=\$table passthrough=yes disabled=yes comment=\"FZ-VPN\"\n\
    }\n\
    \n\
    # 8. Clock: opening hours and the daily renewal need the right time\n\
    :if (\$FZHours != \"always\") do={\n\
      :do {\n\
        :if ([/system ntp client get enabled] = false) do={\n\
          /system ntp client set enabled=yes servers=time.cloudflare.com,pool.ntp.org\n\
          :log warning \"FZ-Apply: NTP client switched on (needed for opening hours)\"\n\
        }\n\
      } on-error={ :log warning \"FZ-Apply: could not check the NTP client. Make sure the clock is right\" }\n\
    }\n\
    \n\
    # 9. Schedulers\n\
    :if ([:len [/system scheduler find name=\"FZ-Reset\"]] = 0) do={\n\
      /system scheduler add name=\"FZ-Reset\" start-date=[/system clock get date] start-time=(\$FZResetTime . \":00\") interval=1d on-event=\"FZ-Reset\" policy=read,write,policy,test\n\
    } else={\n\
      /system scheduler set [find name=\"FZ-Reset\"] start-time=(\$FZResetTime . \":00\")\n\
    }\n\
    :if ([:len [/system scheduler find name=\"FZ-Tick\"]] = 0) do={\n\
      /system scheduler add name=\"FZ-Tick\" start-date=[/system clock get date] start-time=[/system clock get time] interval=1s on-event=\"FZ-Tick\" policy=read,write,policy,test disabled=yes\n\
    }\n\
    \n\
    # 10. Start fresh: the next tick sets queues, users, WiFi and pages\n\
    /system script environment remove [find name=\"FZAddUser\"]\n\
    :set FZDown 0\n\
    :set FZMode \"apply\"\n\
    :set FZBusy false\n\
    /system scheduler enable [find name=\"FZ-Tick\"]\n\
    :log warning (\"FZ-Apply: done. enabled=\" . \$FZEnabled . \" hours=\" . \$FZHours . \" login=\" . \$FZLogin . \" backup=\" . \$FZBackup . \" caps=\" . \$FZPoolMB . \"/\" . \$FZBackupPoolMB . \"MB vpn=\" . \$FZVPN . \" rad\
    ios=\" . [:tostr \$radios])\n"
/system script remove [find name="FZ-Tick"]
/system script add name="FZ-Tick" policy=read,write,policy,test dont-require-permissions=no source=":global FZEnabled; :global FZHours; :global FZBackup; :global FZGraceSec; :global FZVPN; :global FZWGIf; :global FOWGIf\n\
    :global FZMode; :global FZNext; :global FZBusy; :global FZDown; :global FZAddUser\n\
    :global FZPoolMB; :global FZBackupPoolMB; :global FZUsedSL; :global FZUsedMTN; :global FZLastBytes; :global FZSaveTick\n\
    :if ([:typeof \$FZEnabled] = \"nothing\") do={ /system script run FreeWiFi-Settings }\n\
    :if ([:typeof \$FOWGIf] = \"nothing\") do={ /system script run Starlink-Settings }\n\
    :if ([:typeof \$FZDown] = \"nothing\") do={ :set FZDown 0 }\n\
    :if ([:typeof \$FZBusy] = \"nothing\") do={ :set FZBusy false }\n\
    :if ([:typeof \$FZPoolMB] = \"nothing\") do={ :set FZPoolMB 0 }\n\
    :if ([:typeof \$FZBackupPoolMB] = \"nothing\") do={ :set FZBackupPoolMB 1024 }\n\
    :if ([:typeof \$FZUsedSL] = \"nothing\") do={\n\
      :set FZUsedSL 0\n\
      :set FZUsedMTN 0\n\
      :set FZLastBytes -1\n\
      :set FZSaveTick 0\n\
      :do {\n\
        :local c [:toarray [/system scheduler get [find name=\"FZ-Reset\"] comment]]\n\
        :if ([:len \$c] = 3 && (\$c->0) = [/system clock get date]) do={\n\
          :set FZUsedSL [:tonum (\$c->1)]\n\
          :set FZUsedMTN [:tonum (\$c->2)]\n\
        }\n\
      } on-error={}\n\
    }\n\
    :if ([:typeof \$FZAddUser] = \"nothing\") do={\n\
      :global FZAddUser do={\n\
        :global FZDailyTime; :global FZDailyMB; :global FZBackupMB; :global FZMode\n\
        :if ([:len [/ip hotspot user find name=\$1]] = 0) do={\n\
          :local mb \$FZDailyMB\n\
          :if (\$FZMode = \"backup\") do={ :set mb \$FZBackupMB }\n\
          :local off true\n\
          :if (\$FZMode = \"open\" || \$FZMode = \"backup\") do={ :set off false }\n\
          /ip hotspot user add server=FZ name=\$1 password=\$1 mac-address=\$1 profile=FZ-Free limit-uptime=\$FZDailyTime limit-bytes-total=([:tonum \$mb] * 1048576) disabled=\$off comment=\"FZ-Auto\"\n\
        }\n\
      }\n\
    }\n\
    :if (\$FZBusy = false) do={\n\
    :local rtOff false\n\
    :do { :set rtOff [/ip route get [:pick [/ip route find comment=\"FO-Starlink-Main\"] 0] disabled] } on-error={}\n\
    :if (\$rtOff) do={ :set FZDown (\$FZDown + 1) } else={ :set FZDown 0 }\n\
    :local late (\$FZDown >= [:tonum \$FZGraceSec])\n\
    :local tot 0\n\
    :do {\n\
      :set tot ([/ip firewall mangle get [:pick [/ip firewall mangle find comment=\"FZ-Count-Up\"] 0] bytes] + [/ip firewall mangle get [:pick [/ip firewall mangle find comment=\"FZ-Count-Down\"] 0] bytes])\n\
    } on-error={}\n\
    :local delta (\$tot - \$FZLastBytes)\n\
    :if (\$delta < 0) do={ :set delta \$tot }\n\
    :if (\$FZLastBytes < 0) do={ :set delta 0 }\n\
    :set FZLastBytes \$tot\n\
    :if (\$rtOff) do={ :set FZUsedMTN (\$FZUsedMTN + \$delta) } else={ :set FZUsedSL (\$FZUsedSL + \$delta) }\n\
    :set FZSaveTick (\$FZSaveTick + 1)\n\
    :if (\$FZSaveTick >= 600) do={\n\
      :set FZSaveTick 0\n\
      :do { /system scheduler set [find name=\"FZ-Reset\"] comment=([/system clock get date] . \",\" . \$FZUsedSL . \",\" . \$FZUsedMTN) } on-error={}\n\
    }\n\
    :local slFull ([:tonum \$FZPoolMB] > 0 && \$FZUsedSL >= ([:tonum \$FZPoolMB] * 1048576))\n\
    :local mtnFull ([:tonum \$FZBackupPoolMB] > 0 && \$FZUsedMTN >= ([:tonum \$FZBackupPoolMB] * 1048576))\n\
    :local open true\n\
    :if (\$FZHours != \"always\") do={\n\
      :local d [:find \$FZHours \"-\"]\n\
      :local a [:totime ([:pick \$FZHours 0 \$d] . \":00\")]\n\
      :local b [:totime ([:pick \$FZHours (\$d + 1) [:len \$FZHours]] . \":00\")]\n\
      :local t [:totime [/system clock get time]]\n\
      :if (\$a < \$b) do={ :set open (\$t >= \$a && \$t < \$b) } else={ :set open (\$t >= \$a || \$t < \$b) }\n\
      :do { :if ([/system ntp client get status] != \"synchronized\") do={ :set open false } } on-error={}\n\
    }\n\
    :local m \"open\"\n\
    :if (\$rtOff && \$late) do={ :if (\$FZBackup = \"always\") do={ :set m \"backup\" } else={ :set m \"offline\" } }\n\
    :if (\$rtOff && \$mtnFull) do={ :set m \"offline\" }\n\
    :if (!\$rtOff && \$slFull) do={ :set m \"full\" }\n\
    :if (!\$open) do={ :set m \"closed\" }\n\
    :if (\$FZEnabled != \"yes\") do={ :set m \"off\" }\n\
    :local hold (\$m = \"off\" || \$m = \"closed\" || \$m = \"offline\" || \$m = \"full\" || (\$rtOff && \$FZBackup = \"never\"))\n\
    :foreach r in=[/ip firewall filter find comment=\"FZ-Hold\"] do={\n\
      :if ([/ip firewall filter get \$r disabled] = \$hold) do={\n\
        :if (\$hold) do={ /ip firewall filter enable \$r } else={ /ip firewall filter disable \$r }\n\
      }\n\
    }\n\
    :local v false\n\
    :if (\$FZVPN = \"shield\") do={ :set v ([:len [/ip firewall mangle find comment=\"FO-VPN-Shield\" disabled=no]] > 0) }\n\
    :do {\n\
      :if (\$FZVPN = \"lan\") do={ :set v (![/interface wireguard get [find name=\$FOWGIf] disabled]) }\n\
      :if (\$FZVPN = \"own\") do={ :set v (![/interface wireguard get [find name=\$FZWGIf] disabled]) }\n\
    } on-error={ :set v false }\n\
    :foreach r in=[/ip firewall mangle find comment=\"FZ-VPN\"] do={\n\
      :if ([/ip firewall mangle get \$r disabled] = \$v) do={\n\
        :if (\$v) do={ /ip firewall mangle enable \$r } else={ /ip firewall mangle disable \$r }\n\
      }\n\
    }\n\
    :if (\$m != \$FZMode) do={\n\
      :set FZNext \$m\n\
      /system script run FZ-Mode\n\
    }\n\
    :if (\$FZMode = \"open\" || \$FZMode = \"backup\") do={\n\
      :foreach h in=[/ip hotspot host find server=\"FZ\" authorized=no] do={\n\
        :local mac [:tostr [/ip hotspot host get \$h mac-address]]\n\
        :if ([:len [/ip hotspot user find name=\$mac]] = 0) do={\n\
          \$FZAddUser \$mac\n\
          /ip hotspot host remove \$h\n\
        }\n\
      }\n\
    }\n\
    }\n"
/system script remove [find name="FZ-Mode"]
/system script add name="FZ-Mode" policy=read,write,policy,test dont-require-permissions=no source=":global FZMode; :global FZNext; :global FZBusy; :global FZDriver\n\
    :global FZDailyMB; :global FZBackupMB; :global FZSpeedDown; :global FZSpeedUp; :global FZTotalDown; :global FZTotalUp\n\
    :global FZBackupDown; :global FZBackupUp; :global FZBackupTotalDown; :global FZBackupTotalUp\n\
    :local old \$FZMode\n\
    :local new \$FZNext\n\
    :set FZBusy true\n\
    :do {\n\
      :local run do={ :local f [:parse \$1]; :return [\$f] }\n\
      :local live (\$new = \"open\" || \$new = \"backup\")\n\
      :local wifiCmd \"enable\"\n\
      :if (\$new = \"off\") do={ :set wifiCmd \"disable\" }\n\
      :if (\$FZDriver = \"wifi\" || \$FZDriver = \"wireless\") do={\n\
        :do { \$run (\"/interface \" . \$FZDriver . \" \" . \$wifiCmd . \" [find comment=\\\"FZ\\\"]\") } on-error={ :log warning \"FZ: could not switch the guest WiFi\" }\n\
      }\n\
      :local mb \$FZDailyMB\n\
      :local rate (\$FZSpeedUp . \"/\" . \$FZSpeedDown)\n\
      :local total (\$FZTotalUp . \"/\" . \$FZTotalDown)\n\
      :if (\$new = \"backup\") do={\n\
        :set mb \$FZBackupMB\n\
        :set rate (\$FZBackupUp . \"/\" . \$FZBackupDown)\n\
        :set total (\$FZBackupTotalUp . \"/\" . \$FZBackupTotalDown)\n\
      }\n\
      /queue simple set [find name=\"FZ-Guests\"] max-limit=\$total\n\
      /ip hotspot user profile set [find name=\"FZ-Free\"] rate-limit=\$rate\n\
      :if (\$live) do={\n\
        /ip hotspot user set [find comment=\"FZ-Auto\"] limit-bytes-total=([:tonum \$mb] * 1048576) disabled=no\n\
      } else={\n\
        /ip hotspot user disable [find comment=\"FZ-Auto\"]\n\
      }\n\
      /ip hotspot active remove [find server=\"FZ\"]\n\
      :if (\$live) do={ /ip hotspot host remove [find server=\"FZ\" authorized=no] }\n\
      :set FZMode \$new\n\
      /system script run FZ-Page\n\
      :log warning (\"FZ: free WiFi \" . \$old . \" -> \" . \$new)\n\
    } on-error={\n\
      :log error (\"FZ-Mode: failed going \" . \$old . \" -> \" . \$new . \", will retry\")\n\
    }\n\
    :set FZBusy false\n"
/system script remove [find name="FZ-Page"]
/system script add name="FZ-Page" policy=read,write,policy,test dont-require-permissions=no source=":global FZBrand; :global FZLogin; :global FZHours; :global FZResetTime; :global FZMode\n\
    :local brand \$FZBrand\n\
    :local state \$FZMode\n\
    :local login \$FZLogin\n\
    :local hours \$FZHours\n\
    :local reset \$FZResetTime\n\
    :local dir [/ip hotspot profile get [find name=\"FZ\"] html-directory]\n\
    :local put do={\n\
      :local f [/file find name=\$1]\n\
      :if ([:len \$f] > 0) do={ /file set \$f contents=\$2 } else={ /file add name=\$1 contents=\$2 }\n\
    }\n\
    :foreach p in={\"login.html\";\"alogin.html\";\"status.html\";\"logout.html\";\"error.html\";\"redirect.html\";\"rlogin.html\";\"errors.txt\"} do={\n\
      :local c \"\"\n\
      :if (\$p = \"login.html\") do={ :set c (\"<!DOCTYPE html>\\n<html><head>\\n<meta charset=\\\"utf-8\\\"><meta name=\\\"viewport\\\" content=\\\"width=device-width,initial-scale=1\\\">\\n<meta http-equiv=\\\"pragma\\\" cont\
    ent=\\\"no-cache\\\"><meta http-equiv=\\\"expires\\\" content=\\\"-1\\\">\\n<title>\" . \$brand . \"</title>\\n<style>\\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220\
    ;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spaci\
    ng:-.01em}\\nh1 b{color:#34d399}\\np{color:#cbd5e1;margin:.75rem 0}\\nsmall{display:block;color:#94a3b8;margin-top:1rem}\\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem \
    2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\\n</style>\\n</head><body><main>\\n<h1><b>&#9679;</b> \" . \$brand . \"</h1>\\n<p id=\\\"m\\\">Connecting&hellip;</p>\\n<form name=\\\"f\\\" ac\
    tion=\\\"\\\$(link-login-only)\\\" method=\\\"post\\\">\\n<input type=\\\"hidden\\\" name=\\\"username\\\" value=\\\"\\\$(mac)\\\">\\n<input type=\\\"hidden\\\" name=\\\"password\\\" value=\\\"\\\$(mac)\\\">\\n<input type=\\\"hidden\\\" name=\\\"d\
    st\\\" value=\\\"\\\$(link-orig)\\\">\\n<input type=\\\"hidden\\\" name=\\\"popup\\\" value=\\\"false\\\">\\n<button id=\\\"b\\\" hidden>Connect free</button>\\n</form>\\n<small id=\\\"n\\\"></small>\\n</main>\\n<script>\\nvar st=\\\"\" \
    . \$state . \"\\\",lm=\\\"\" . \$login . \"\\\",hrs=\\\"\" . \$hours . \"\\\",rst=\\\"\" . \$reset . \"\\\",e=\\\"\\\$(error)\\\";\\nvar m=document.getElementById(\\\"m\\\"),b=document.getElementById(\\\"b\\\"),n=document.getElementById(\\\"n\
    \\\");\\nfunction say(a,c){m.textContent=a;n.textContent=c||\\\"\\\"}\\nfunction tries(k){try{if(k!=null)sessionStorage.fz=k;return +(sessionStorage.fz||0)}catch(x){return 9}}\\nvar lim={FZ_TIME:\\\"You have use\
    d today's free time.\\\",FZ_DATA:\\\"You have used today's free data.\\\"};\\nif(st==\\\"closed\\\")say(\\\"Free WiFi is closed right now.\\\",\\\"Open daily \\\"+hrs+\\\".\\\");\\nelse if(st==\\\"offline\\\")say(\\\"Free WiFi is \
    taking a short break.\\\",\\\"Please try again in a few minutes.\\\");\\nelse if(st==\\\"full\\\")say(\\\"Free WiFi has used up today's data.\\\",\\\"It is back at \\\"+rst+\\\".\\\");\\nelse if(st==\\\"off\\\")say(\\\"Free WiFi i\
    s not available right now.\\\");\\nelse if(lim[e])say(lim[e],\\\"Your free allowance renews at \\\"+rst+\\\".\\\");\\nelse if(e==\\\"FZ_BUSY\\\")say(\\\"This device is already connected.\\\");\\nelse if(e&&tries()<3){trie\
    s(tries()+1);say(\\\"Connecting…\\\");setTimeout(function(){document.f.submit()},2500)}\\nelse if(e){say(\\\"We could not connect you.\\\",\\\"Tap to try again.\\\");b.hidden=false;tries(0)}\\nelse if(lm==\\\"auto\\\")\
    document.f.submit();\\nelse{say(\\\"Free internet. No sign-up needed.\\\");b.hidden=false}\\n</script>\\n</body></html>\\n\") }\n\
      :if (\$p = \"alogin.html\") do={ :set c (\"<!DOCTYPE html>\\n<html><head>\\n<meta charset=\\\"utf-8\\\"><meta name=\\\"viewport\\\" content=\\\"width=device-width,initial-scale=1\\\">\\n<meta http-equiv=\\\"pragma\\\" con\
    tent=\\\"no-cache\\\"><meta http-equiv=\\\"expires\\\" content=\\\"-1\\\">\\n<title>\" . \$brand . \"</title>\\n<style>\\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b122\
    0;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spac\
    ing:-.01em}\\nh1 b{color:#34d399}\\np{color:#cbd5e1;margin:.75rem 0}\\nsmall{display:block;color:#94a3b8;margin-top:1rem}\\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85re\
    m 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\\n</style>\\n<meta http-equiv=\\\"refresh\\\" content=\\\"2; url=\\\$(link-redirect)\\\">\\n</head><body><main>\\n<h1><b>&#9679;</b> \" . \$b\
    rand . \"</h1>\\n<p>You're online. Enjoy!</p>\\n<small>\\\$(if session-time-left)Time left today: \\\$(session-time-left)\\\$(endif)</small>\\n</main>\\n<script>try{sessionStorage.fz=0}catch(x){}</script>\\n</bod\
    y></html>\\n\") }\n\
      :if (\$p = \"status.html\") do={ :set c (\"<!DOCTYPE html>\\n<html><head>\\n<meta charset=\\\"utf-8\\\"><meta name=\\\"viewport\\\" content=\\\"width=device-width,initial-scale=1\\\">\\n<meta http-equiv=\\\"pragma\\\" con\
    tent=\\\"no-cache\\\"><meta http-equiv=\\\"expires\\\" content=\\\"-1\\\">\\n<title>\" . \$brand . \"</title>\\n<style>\\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b122\
    0;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spac\
    ing:-.01em}\\nh1 b{color:#34d399}\\np{color:#cbd5e1;margin:.75rem 0}\\nsmall{display:block;color:#94a3b8;margin-top:1rem}\\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85re\
    m 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\\n</style>\\n<meta http-equiv=\\\"refresh\\\" content=\\\"60\\\">\\n</head><body><main>\\n<h1><b>&#9679;</b> \" . \$brand . \"</h1>\\n<p>You'\
    re online.</p>\\n<p>\\\$(if session-time-left)Time left today: \\\$(session-time-left)<br>\\\$(endif)\\\$(if remain-bytes-total)Data left today: <span id=\\\"d\\\">\\\$(remain-bytes-total)</span>\\\$(endif)</p>\\n<smal\
    l>Your free allowance renews at \" . \$reset . \".</small>\\n</main>\\n<script>var d=document.getElementById(\\\"d\\\");if(d){var v=+d.textContent;if(v>=0)d.textContent=v>=1048576\\\?Math.floor(v/1048576)+\\\" MB\\\
    \":Math.floor(v/1024)+\\\" KB\\\"}</script>\\n</body></html>\\n\") }\n\
      :if (\$p = \"logout.html\") do={ :set c (\"<!DOCTYPE html>\\n<html><head>\\n<meta charset=\\\"utf-8\\\"><meta name=\\\"viewport\\\" content=\\\"width=device-width,initial-scale=1\\\">\\n<meta http-equiv=\\\"pragma\\\" con\
    tent=\\\"no-cache\\\"><meta http-equiv=\\\"expires\\\" content=\\\"-1\\\">\\n<title>\" . \$brand . \"</title>\\n<style>\\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b122\
    0;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spac\
    ing:-.01em}\\nh1 b{color:#34d399}\\np{color:#cbd5e1;margin:.75rem 0}\\nsmall{display:block;color:#94a3b8;margin-top:1rem}\\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85re\
    m 2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\\n</style>\\n</head><body><main>\\n<h1><b>&#9679;</b> \" . \$brand . \"</h1>\\n<p>You're signed out. See you soon!</p>\\n</main></bod\
    y></html>\\n\") }\n\
      :if (\$p = \"error.html\") do={ :set c (\"<!DOCTYPE html>\\n<html><head>\\n<meta charset=\\\"utf-8\\\"><meta name=\\\"viewport\\\" content=\\\"width=device-width,initial-scale=1\\\">\\n<meta http-equiv=\\\"pragma\\\" cont\
    ent=\\\"no-cache\\\"><meta http-equiv=\\\"expires\\\" content=\\\"-1\\\">\\n<title>\" . \$brand . \"</title>\\n<style>\\nbody{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b1220\
    ;color:#e5e7eb;min-height:100vh;display:flex;align-items:center;justify-content:center}\\nmain{max-width:22rem;padding:2rem 1.5rem;text-align:center}\\nh1{font-size:1.7rem;margin:0 0 .25rem;letter-spaci\
    ng:-.01em}\\nh1 b{color:#34d399}\\np{color:#cbd5e1;margin:.75rem 0}\\nsmall{display:block;color:#94a3b8;margin-top:1rem}\\nbutton{font:inherit;font-weight:600;border:0;border-radius:.75rem;padding:.85rem \
    2.2rem;margin-top:.5rem;background:#34d399;color:#052e1f;cursor:pointer}\\n</style>\\n</head><body><main>\\n<h1><b>&#9679;</b> \" . \$brand . \"</h1>\\n<p>Something went wrong.</p>\\n<small>Turn WiFi off and \
    on again, then try once more.</small>\\n</main></body></html>\\n\") }\n\
      :if (\$p = \"redirect.html\") do={ :set c (\"<html><head><meta http-equiv=\\\"refresh\\\" content=\\\"0; url=\\\$(link-redirect)\\\"></head><body></body></html>\\n\") }\n\
      :if (\$p = \"rlogin.html\") do={ :set c (\"<html><head><meta http-equiv=\\\"refresh\\\" content=\\\"0; url=\\\$(link-redirect)\\\"></head><body></body></html>\\n\") }\n\
      :if (\$p = \"errors.txt\") do={ :set c (\"# Free WiFi: short codes, turned into friendly text by login.html\\ninternal-error = FZ_ERROR\\nconfig-error = FZ_ERROR\\nnot-logged-in = FZ_ERROR\\nippool-empty = \
    FZ_ERROR\\nshutting-down = FZ_ERROR\\nuser-session-limit = FZ_BUSY\\nlicense-session-limit = FZ_ERROR\\nwrong-mac-username = FZ_USER\\nchap-missing = FZ_ERROR\\ninvalid-username = FZ_USER\\ninvalid-mac = FZ_\
    USER\\nuptime-limit = FZ_TIME\\ntraffic-limit = FZ_DATA\\nradius-timeout = FZ_ERROR\\nauth-in-progress = FZ_WAIT\\nradius-reply = FZ_ERROR\\n\") }\n\
      :do { \$put (\$dir . \"/\" . \$p) \$c } on-error={ :log error (\"FZ-Page: could not write \" . \$dir . \"/\" . \$p) }\n\
    }\n"
/system script remove [find name="FZ-Reset"]
/system script add name="FZ-Reset" policy=read,write,policy,test dont-require-permissions=no source="# FZ-Reset: runs daily at FZResetTime. Renews every device's allowance and\n\
    # forgets devices that are no longer around (keeps the user list short,\n\
    # also of phones that changed their random MAC).\n\
    :global FZMode; :global FZBusy; :global FZUsedSL; :global FZUsedMTN\n\
    # The guests' daily data caps start again\n\
    :set FZUsedSL 0\n\
    :set FZUsedMTN 0\n\
    /system scheduler set [find name=\"FZ-Reset\"] comment=([/system clock get date] . \",0,0\")\n\
    :local here [:toarray \"\"]\n\
    :foreach h in=[/ip hotspot host find server=\"FZ\"] do={ :set here (\$here, [:tostr [/ip hotspot host get \$h mac-address]]) }\n\
    :local gone 0\n\
    :foreach u in=[/ip hotspot user find comment=\"FZ-Auto\"] do={\n\
      :if ([:typeof [:find \$here [/ip hotspot user get \$u name]]] != \"num\") do={\n\
        /ip hotspot user remove \$u\n\
        :set gone (\$gone + 1)\n\
      }\n\
    }\n\
    /ip hotspot user reset-counters [find comment=\"FZ-Auto\"]\n\
    /ip hotspot active remove [find server=\"FZ\"]\n\
    :if (\$FZMode = \"open\" || \$FZMode = \"backup\") do={ /ip hotspot host remove [find server=\"FZ\" authorized=no] }\n\
    :log warning (\"FZ: daily allowance renewed, \" . \$gone . \" old devices forgotten\")\n"
/system script remove [find name="FZ-Toggle"]
/system script add name="FZ-Toggle" policy=read,write,policy,test dont-require-permissions=no source="# FZ-Toggle: switches the free WiFi on or off and saves the choice in\n\
    # FreeWiFi-Settings (survives reboots). Takes effect within a second.\n\
    :global FZEnabled\n\
    /system script run FreeWiFi-Settings\n\
    :local now \"yes\"\n\
    :if (\$FZEnabled = \"yes\") do={ :set now \"no\" }\n\
    :local key \":global FZEnabled \\\"\"\n\
    :local src [/system script get [find name=\"FreeWiFi-Settings\"] source]\n\
    :local a [:find \$src \$key]\n\
    :if ([:typeof \$a] != \"num\") do={ :error \"FZ-Toggle: FZEnabled line not found in FreeWiFi-Settings\" }\n\
    :local s (\$a + [:len \$key])\n\
    :local e [:find \$src \"\\\"\" \$s]\n\
    /system script set [find name=\"FreeWiFi-Settings\"] source=([:pick \$src 0 \$s] . \$now . [:pick \$src \$e [:len \$src]])\n\
    :set FZEnabled \$now\n\
    :if (\$now = \"yes\") do={ :log warning \"FZ: free WiFi switched ON\" } else={ :log warning \"FZ: free WiFi switched OFF\" }\n\
    :put (\"Free WiFi is now \" . \$now)\n"
/system script remove [find name="FZ-Status"]
/system script add name="FZ-Status" policy=read,write,policy,test dont-require-permissions=no source="# FZ-Status: one-screen summary of the free WiFi. Prints in Terminal and\n\
    # writes to the Log (so it also works from WebFig \"Run Script\").\n\
    :global FZMode; :global FZEnabled; :global FZHours; :global FZLogin; :global FZBackup; :global FZGraceSec\n\
    :global FZVPN; :global FZWGProfile; :global FZDailyTime; :global FZDailyMB; :global FZSpeedDown; :global FZSpeedUp\n\
    :global FZTotalDown; :global FZTotalUp; :global FZBackupMB; :global FZBackupDown; :global FZBackupUp; :global FZDown\n\
    :global FZSSID; :global FZResetTime; :global FZPoolMB; :global FZBackupPoolMB; :global FZUsedSL; :global FZUsedMTN\n\
    :if ([:typeof \$FZEnabled] = \"nothing\") do={ /system script run FreeWiFi-Settings }\n\
    :local out do={ :put \$1; :log info (\"FZ-Status: \" . \$1) }\n\
    \n\
    :local vpnOn \"no\"\n\
    :if ([:len [/ip firewall mangle find comment=\"FZ-VPN\" disabled=no]] > 0) do={ :set vpnOn \"yes\" }\n\
    :local hold \"no\"\n\
    :if ([:len [/ip firewall filter find comment=\"FZ-Hold\" disabled=no]] > 0) do={ :set hold \"yes\" }\n\
    :local ntp \"not checked\"\n\
    :do { :set ntp [/system ntp client get status] } on-error={}\n\
    :local cap do={ :if ([:tonum \$1] > 0) do={ :return (\$1 . \" MB\") }; :return \"no cap\" }\n\
    :local usedSL ([:tonum \$FZUsedSL] / 1048576)\n\
    :local usedMTN ([:tonum \$FZUsedMTN] / 1048576)\n\
    :local vpn \$FZVPN\n\
    :if (\$FZVPN = \"own\") do={ :set vpn (\"own (\" . \$FZWGProfile . \")\") }\n\
    \n\
    \$out (\"State           : \" . \$FZMode . \"  (enabled \" . \$FZEnabled . \", hours \" . \$FZHours . \")\")\n\
    \$out (\"WiFi name       : \" . \$FZSSID . \"  (login \" . \$FZLogin . \")\")\n\
    \$out (\"Devices online  : \" . [:len [/ip hotspot active find server=\"FZ\"]] . \" of \" . [:len [/ip hotspot host find server=\"FZ\"]] . \" connected\")\n\
    \$out (\"Devices today   : \" . [:len [/ip hotspot user find comment=\"FZ-Auto\"]] . \" (renews \" . \$FZResetTime . \")\")\n\
    \$out (\"Free allowance  : \" . \$FZDailyTime . \", \" . \$FZDailyMB . \" MB, \" . \$FZSpeedDown . \"/\" . \$FZSpeedUp . \" per device, \" . \$FZTotalDown . \"/\" . \$FZTotalUp . \" total\")\n\
    \$out (\"When primary down: \" . \$FZBackup . \" after \" . \$FZGraceSec . \"s (down now \" . \$FZDown . \"s)\")\n\
    \$out (\"Backup allowance: \" . \$FZBackupMB . \" MB, \" . \$FZBackupDown . \"/\" . \$FZBackupUp . \" per device\")\n\
    \$out (\"Guests today    : Starlink \" . \$usedSL . \" MB of \" . [\$cap \$FZPoolMB] . \", MTN \" . \$usedMTN . \" MB of \" . [\$cap \$FZBackupPoolMB])\n\
    \$out (\"Guest VPN       : \" . \$vpn . \", in tunnel now \" . \$vpnOn)\n\
    \$out (\"Traffic held    : \" . \$hold)\n\
    \$out (\"Clock           : \" . [/system clock get time] . \" (NTP \" . \$ntp . \")\")\n"

# 2. Settings: kept if present
:if ([:len [/system script find name="FreeWiFi-Settings"]] = 0) do={
  /system script add name="FreeWiFi-Settings" policy=read,write,policy,test source="# ================================================================\n\
    #  FREE WIFI (FREEMIUM) SETTINGS  (FZ v1)\n\
    #  1. Change the values below.  2. Run the FZ-Apply script.\n\
    #  Keep the quotes where they are. Lines starting with # are notes.\n\
    #  Guests only ever see FZBrand / FZSSID. Your links are never named.\n\
    # ================================================================\n\
    \n\
    # ---- On / off and opening hours ---------------------------------\n\
    # \"yes\" = free WiFi on, \"no\" = guest WiFi switched off\n\
    # (quick switch without editing: /system script run FZ-Toggle)\n\
    :global FZEnabled \"yes\"\n\
    # \"always\", or opening hours like \"06:00-23:00\" (overnight: \"18:00-02:00\")\n\
    :global FZHours \"always\"\n\
    \n\
    # ---- What guests see ---------------------------------------------\n\
    :global FZBrand \"Zuma WiFi\"\n\
    :global FZSSID \"Zuma Free WiFi\"\n\
    # Guest WiFi password. \"\" = open network (normal for free WiFi)\n\
    :global FZWiFiPass \"\"\n\
    # Radios that carry the guest WiFi: \"auto\" (all) or e.g. \"wlan1,wlan2\"\n\
    :global FZRadios \"auto\"\n\
    \n\
    # ---- How guests connect ------------------------------------------\n\
    # \"auto\"  = online straight away; the page only shows when a limit is hit\n\
    # \"click\" = a page with a \"Connect free\" button (about once a day)\n\
    :global FZLogin \"auto\"\n\
    \n\
    # ---- Free allowance, per device, per day --------------------------\n\
    # Online time per day (\"0\" = no time limit)\n\
    :global FZDailyTime \"1h\"\n\
    # Data per day in MB (0 = no data limit)\n\
    :global FZDailyMB 300\n\
    # Speed per device\n\
    :global FZSpeedDown \"2M\"\n\
    :global FZSpeedUp \"1M\"\n\
    # All free devices together (keeps your own devices fast)\n\
    :global FZTotalDown \"10M\"\n\
    :global FZTotalUp \"3M\"\n\
    # Time the daily allowance renews\n\
    :global FZResetTime \"00:00\"\n\
    # Log a device out after this long without traffic (stops the clock)\n\
    :global FZIdle \"5m\"\n\
    \n\
    # ---- Daily data cap for ALL free devices together ----------------\n\
    # On Starlink, MB per day (0 = no cap). When it is used up, guests see\n\
    # \"used up today's data\" until FZResetTime\n\
    :global FZPoolMB 0\n\
    # On MTN, MB per day (0 = no cap). When it is used up, guests pause while\n\
    # on MTN and are back as soon as Starlink is\n\
    :global FZBackupPoolMB 1024\n\
    \n\
    # ---- When Starlink drops -----------------------------------------\n\
    # \"never\"  = guests use Starlink only. They pause during drops and, after\n\
    #            FZGraceSec, see \"short break\" until Starlink is back\n\
    # \"short\"  = guests ride MTN for up to FZGraceSec, then see \"short break\"\n\
    # \"always\" = guests stay online on MTN; after FZGraceSec the backup\n\
    #            limits below apply until Starlink is back\n\
    :global FZBackup \"short\"\n\
    :global FZGraceSec 60\n\
    # Backup limits (only with \"always\")\n\
    :global FZBackupMB 50\n\
    :global FZBackupDown \"512k\"\n\
    :global FZBackupUp \"256k\"\n\
    :global FZBackupTotalDown \"2M\"\n\
    :global FZBackupTotalUp \"1M\"\n\
    \n\
    # ---- VPN for guest traffic ---------------------------------------\n\
    # \"off\"    = guests go straight out\n\
    # \"shield\" = guests follow the LAN VPN shield (in the VPN when the LAN is)\n\
    # \"lan\"    = guests always use the LAN's VPN tunnel\n\
    # \"own\"    = guests always use their own tunnel, made from the WG-Profiles\n\
    #            profile named in FZWGProfile (must not be the LAN's profile)\n\
    # While a tunnel is paused, guests go straight out.\n\
    :global FZVPN \"off\"\n\
    :global FZWGProfile \"\"\n\
    :global FZWGIf \"wg-guest\"\n\
    \n\
    # ---- Guest network (only change if it clashes with your LAN) ------\n\
    :global FZGateway \"10.77.0.1\"\n\
    :global FZNetwork \"10.77.0.0/23\"\n\
    :global FZPool \"10.77.0.10-10.77.1.250\"\n\
    :global FZLease \"15m\"\n"
} else={
  # Upgrade: add settings that are new in this version, keep your values
  :local s [/system script get [find name="FreeWiFi-Settings"] source]
  :if ([:typeof [:find $s ":global FZPoolMB "]] != "num") do={
    :local add "# ---- Daily data cap for ALL free devices together ----------------\n\
    # On Starlink, MB per day (0 = no cap). When it is used up, guests see\n\
    # \"used up today's data\" until FZResetTime\n\
    :global FZPoolMB 0\n\
    # On MTN, MB per day (0 = no cap). When it is used up, guests pause while\n\
    # on MTN and are back as soon as Starlink is\n\
    :global FZBackupPoolMB 1024\n\
    \n"
    :local a [:find $s "# ---- When Starlink drops"]
    :if ([:typeof $a] = "num") do={ :set s ([:pick $s 0 $a] . $add . [:pick $s $a [:len $s]]) } else={ :set s ($s . "
" . $add) }
    :log warning "FZ v1: added FZPoolMB to FreeWiFi-Settings"
  }
  /system script set [find name="FreeWiFi-Settings"] source=$s
}

# 3. Build the free WiFi
/system script run FZ-Apply
:log warning "FZ v1: install finished"
:put "Free WiFi installed. Run /system script run FZ-Status to check."
