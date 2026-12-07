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
