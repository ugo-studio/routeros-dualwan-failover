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
