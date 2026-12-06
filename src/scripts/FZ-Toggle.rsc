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
