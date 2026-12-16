# For bin/self-host: HTTPS with Tailscale or a Cloudflare Tunnel.

# How it's reached now, from .env or the file named: off, tailscale, funnel, cloudflare or by-hand.
https_way() {
  local now
  now=$(setting WX_HTTPS "$1")
  if [ "$(setting WX_SCHEME "$1")" != https ]; then now=off; fi
  say "${now:-by-hand}"
}

change_https() {
  need_setup
  not_stopped
  local old_url
  old_url=$(public_url)
  [ "$way" = "$(https_way .env)" ] ||
    confirm "This changes the server's address. Everyone has to sign in again on each device, at the new address.
Open the apps and let them sync first. Changes a device hasn't synced are lost."
  ask_settings .env
  write_settings
  say "The new settings are in .env. Starting the server with them."
  start
  say ""
  say_moved "$old_url"
  wait_for_https
  status
}

# Sets $tailscale, and $tailscale_name to this machine's name. Stops when it isn't signed in.
find_tailscale() {
  local status sudo="sudo "
  tailscale=tailscale
  command -v tailscale >/dev/null || tailscale=/Applications/Tailscale.app/Contents/MacOS/Tailscale # the Mac app's
  command -v "$tailscale" >/dev/null || die "Tailscale isn't installed. Install it and sign in, then run this again:" "  https://tailscale.com/download"
  status=$("$tailscale" status --json --peers=false 2>/dev/null)
  on_mac && sudo=""
  case $status in
    *'"BackendState": "Running"'*) ;;
    *'"BackendState"'*) die "Tailscale isn't signed in. Sign in, then run this again:" "  ${sudo}tailscale up" ;;
    *) die "Tailscale isn't running. Start it, then run this again." ;;
  esac
  # Without peers, the only DNSName is this machine's. It ends in a dot.
  tailscale_name=$(say "$status" | sed -n 's/.*"DNSName": "\([^"]*[^".]\)\.\{0,1\}".*/\1/p' | sed -n 1p)
  [ -n "$tailscale_name" ] || die "This machine has no Tailscale name. Turn on MagicDNS, then run this again:" "  https://login.tailscale.com/admin/dns"
  if [ "$way" = tailscale ]; then
    case $status in
      *'"CertDomains": ['*) ;;
      *) die "Your Tailscale network has no HTTPS certificates yet. Turn on HTTPS Certificates, then run this again:" "  https://login.tailscale.com/admin/dns" ;;
    esac
  fi
  # Changing funnel and serve takes sudo, unless this user is Tailscale's operator.
  if [ -n "$sudo" ] && [ "$(id -u)" != 0 ]; then
    case $("$tailscale" debug prefs 2>/dev/null) in *"\"OperatorUser\": \"$(id -un)\""*) ;; *) tailscale="sudo $tailscale" ;; esac
  fi
}

# What Tailscale's HTTPS port $1 leads to: nothing, an address, or "something else".
leads_to() {
  ${tailscale#sudo } serve status --json 2>/dev/null | awk -v port="$1" '
    index($0, ":" port "\": {") || index($0, "\"" port "\": {") { used = 1 }
    index($0, ":" port "\": {") { here = 1 }
    here && /"Proxy"/ { gsub(/.*"Proxy": "|".*/, ""); print; used = 0; exit }
    END { if (used) print "something else" }'
}

# Whether Funnel lets the internet in on Tailscale's HTTPS port $1.
is_public() { case $(${tailscale#sudo } serve status --json 2>/dev/null) in *":$1\": true"*) ;; *) return 1 ;; esac; }

# Sets $address and $files_url, and opens both.
open_tailscale() {
  local verb=funnel files_port=8443 leads
  [ "$way" = funnel ] || verb=serve
  find_tailscale
  address=$tailscale_name
  case $(leads_to 8443) in "" | *":$storage_port" | *":$storage_port_before") ;; *) files_port=10000 ;; esac
  files_url=https://$address:$files_port
  if tailscale_open 443 "$port" && tailscale_open $files_port "$storage_port"; then return; fi

  if [ "$way" = funnel ]; then
    confirm "This opens your server to the internet, at https://$address. Anyone can open its sign-in page."
  fi
  leads=$(leads_to 443)
  case $leads in
    "" | *":$port" | *":$port_before") ;;
    *) [ -z "$yes" ] || die "Tailscale's port 443 already leads to $leads. Nothing was changed. Turn that off first, or run this without --yes to replace it."
       confirm "Tailscale's port 443 already leads to $leads. This replaces it." ;;
  esac
  case $(leads_to $files_port) in
    "" | *":$storage_port" | *":$storage_port_before") ;;
    *) die "Tailscale's ports 8443 and 10000 are both in use. Files need one of them." ;;
  esac
  say "If Tailscale shows a link, open it and allow what it asks. This goes on by itself after that."
  opened=$way
  run $tailscale $verb --bg --https=443 "localhost:$port" && run $tailscale $verb --bg --https=$files_port "localhost:$storage_port" ||
    die "Tailscale didn't open it. .env wasn't changed. When that's fixed, run this again."
  tailscale_open 443 "$port" && tailscale_open $files_port "$storage_port" ||
    die "Tailscale isn't showing what it should. .env wasn't changed. Look at:" "  tailscale $verb status"
}

# tailscale_open <its port> <port on this machine>: whether that's open already, the chosen way.
tailscale_open() {
  case $(leads_to "$1") in *":$2") ;; *) return 1 ;; esac
  if [ "$way" = funnel ]; then is_public "$1"; else ! is_public "$1"; fi
}

# Closes what open_tailscale opened for $1 (tailscale or funnel), and nothing else. $2 is the
# address for files.
close_tailscale() {
  local verb=funnel files_port
  [ "$1" = funnel ] || verb=serve
  find_tailscale
  files_port=${2##*:}
  case $(leads_to 443) in *":$port_before") run $tailscale $verb --https=443 off ;; esac
  case $(leads_to "$files_port") in *":$storage_port_before") run $tailscale $verb --https="$files_port" off ;; esac
}

# Asks for the two names and says what to enter at Cloudflare. $1 is the way it was reached
# until now, and $2 the file with the answers so far.
open_cloudflare() {
  local server="" files=""
  if [ "$1" = cloudflare ]; then
    server=$(setting WX_HOST "$2") files=$(setting STORAGE_PUBLIC_URL "$2") files=${files#https://}
  fi
  ask_address "The address for Wxnderlist, like wx.example.com" "$address" "$server" "" --address
  address=$answer
  ask_address "The address for files, like wx-files.example.com" "$storage_address" "$files" "" --storage-address
  [ "$answer" != "$address" ] || die "The server and the files need different addresses."
  files_url=https://$answer
  if [ -z "$restoring" ] && [ "$1" = cloudflare ] && [ "$server" = "$address" ] && [ "$files" = "$answer" ]; then return; fi
  say "" "In Cloudflare's dashboard, go to Networking ▸ Tunnels and make a tunnel." \
    "Run the install command it shows on this machine." \
    "Then add two published applications to the tunnel:" "" \
    "  Hostname: $address" "  Service:  http://localhost:$port" "" \
    "  Hostname: $answer" "  Service:  http://localhost:$storage_port" ""
  ! interactive || read -r -p "Press Return when that's done. " _
}
