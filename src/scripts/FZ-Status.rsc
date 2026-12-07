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
