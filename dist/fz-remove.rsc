# ================================================================
#  FZ REMOVE: takes the free WiFi add-on off the router completely.
#  The failover (FO v2) and your VPN profiles are not touched.
#  FreeWiFi-Settings is kept as FreeWiFi-Settings-old.
#  Import:  /import file-name=fz-remove.rsc
# ================================================================
:log warning "FZ remove: started"

# 1. Stop the loops first
/system scheduler remove [find name="FZ-Tick"]
/system scheduler remove [find name="FZ-Reset"]
:foreach n in={"FZAddUser";"FZMode";"FZNext";"FZBusy";"FZDown";"FZDriver";"FZUsedSL";"FZUsedMTN";"FZLastBytes";"FZSaveTick"} do={
  /system script environment remove [find name=$n]
}

# 2. Hotspot, users and pages
/ip hotspot active remove [find server="FZ"]
/ip hotspot host remove [find server="FZ"]
:foreach u in=[/ip hotspot user find comment="FZ-Auto"] do={
  /ip hotspot cookie remove [find user=[/ip hotspot user get $u name]]
  /ip hotspot user remove $u
}
/ip hotspot remove [find name="FZ"]
/ip hotspot profile remove [find name="FZ"]
/ip hotspot user profile remove [find name="FZ-Free"]
/file remove [find name="fz"]
/file remove [find name="flash/fz"]

# 3. Guest WiFi (either driver)
:do { :local f [:parse "/interface wifi remove [find comment=\"FZ\"]"]; $f } on-error={}
:do { :local f [:parse "/interface wireless remove [find comment=\"FZ\"]"]; $f } on-error={}
:do { :local f [:parse "/interface wireless security-profiles remove [find name=\"fz-sec\"]"]; $f } on-error={}

# 4. Firewall, queue, VPN
/ip firewall filter remove [find comment~"^FZ-"]
/ip firewall mangle remove [find comment~"^FZ-"]
/ip firewall nat remove [find comment~"^FZ-"]
/ip firewall address-list remove [find list="FZ-Net"]
/ip firewall address-list remove [find list="FZ-Block"]
:do { /ipv6 firewall filter remove [find comment="FZ-In"] } on-error={}
/queue simple remove [find name="FZ-Guests"]
/queue type remove [find name="FZ-fq"]
/ip route remove [find comment="FZ-VPN-Default"]
/routing table remove [find name="FZ-VPN"]
/ip address remove [find comment~"^FZ-WG"]
/interface wireguard remove [find comment="FZ-WG"]

# 5. Guest network
/ip dhcp-server remove [find name="fz-dhcp"]
/ip dhcp-server network remove [find comment="FZ"]
/ip pool remove [find name="fz-pool"]
/ip address remove [find comment="FZ"]
/interface bridge filter remove [find comment="FZ"]
/interface bridge port remove [find comment="FZ"]
/interface bridge remove [find name="fz-bridge"]

# 6. Scripts
:foreach n in={"FZ-Apply";"FZ-Tick";"FZ-Mode";"FZ-Page";"FZ-Reset";"FZ-Toggle";"FZ-Status"} do={
  /system script remove [find name=$n]
}
/system script remove [find name="FreeWiFi-Settings-old"]
/system script set [find name="FreeWiFi-Settings"] name="FreeWiFi-Settings-old"

:log warning "FZ remove: done"
:put "Free WiFi removed. Your settings are kept in FreeWiFi-Settings-old."
