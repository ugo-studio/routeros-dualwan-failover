# FZ-Tick: runs every second. Works out what the free WiFi should be doing
# (off, closed, open, backup, offline), keeps the hold and VPN rules in line
# and creates a user for each new device. Changes are made by FZ-Mode.
:global FZEnabled; :global FZHours; :global FZBackup; :global FZGraceSec; :global FZVPN; :global FZWGIf; :global FOWGIf
:global FZMode; :global FZNext; :global FZBusy; :global FZDown; :global FZAddUser
:if ([:typeof $FZEnabled] = "nothing") do={ /system script run FreeWiFi-Settings }
:if ([:typeof $FOWGIf] = "nothing") do={ /system script run Starlink-Settings }
:if ([:typeof $FZDown] = "nothing") do={ :set FZDown 0 }
:if ([:typeof $FZBusy] = "nothing") do={ :set FZBusy false }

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
:if (!$open) do={ :set m "closed" }
:if ($FZEnabled != "yes") do={ :set m "off" }

# Hold: no guest traffic leaves the router
:local hold ($m = "off" || $m = "closed" || $m = "offline" || ($rtOff && $FZBackup = "never"))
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
