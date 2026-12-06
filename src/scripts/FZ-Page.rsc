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
  :if ($p = "login.html") do={ :set c {{PAGE:login.html}} }
  :if ($p = "alogin.html") do={ :set c {{PAGE:alogin.html}} }
  :if ($p = "status.html") do={ :set c {{PAGE:status.html}} }
  :if ($p = "logout.html") do={ :set c {{PAGE:logout.html}} }
  :if ($p = "error.html") do={ :set c {{PAGE:error.html}} }
  :if ($p = "redirect.html") do={ :set c {{PAGE:redirect.html}} }
  :if ($p = "rlogin.html") do={ :set c {{PAGE:rlogin.html}} }
  :if ($p = "errors.txt") do={ :set c {{PAGE:errors.txt}} }
  :do { $put ($dir . "/" . $p) $c } on-error={ :log error ("FZ-Page: could not write " . $dir . "/" . $p) }
}
