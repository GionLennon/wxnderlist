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

# Sets $tailscale_name to this machine's name. Stops when Tailscale isn't ready for it.
find_tailscale() {
  local status tailscale=tailscale sudo="sudo "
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
}

# Says the two Tailscale commands that let the server and its files in, as for Cloudflare: the
# person runs them. Sets $address and $files_url. $1 is the way it was reached until now, and
# $2 the file with the answers so far.
open_tailscale() {
  local verb=funnel files_port=8443 before
  [ "$way" = funnel ] || verb=serve
  find_tailscale
  address=$tailscale_name
  # The files' port it had (10000, when something else had 8443).
  before=$(setting STORAGE_PUBLIC_URL "$2")
  case $before in "https://$address:"*) files_port=${before##*:} ;; esac
  files_url=https://$address:$files_port
  if [ -z "$restoring" ] && [ "$1" = "$way" ] && [ "$port" = "$port_before" ] && [ "$storage_port" = "$storage_port_before" ]; then return; fi
  [ "$way" != funnel ] || confirm "This opens your server to the internet, at https://$address. Anyone can open its sign-in page."
  say "" "Run these two commands on this machine (on Linux, with sudo)." \
    "If Tailscale shows a link, open it and allow what it asks." "" \
    "  tailscale $verb --bg --https=443 localhost:$port" \
    "  tailscale $verb --bg --https=$files_port localhost:$storage_port" ""
  ! interactive || read -r -p "Press Return when that's done. " _
}

# Says how to close what Tailscale opened. $1 is tailscale or funnel, $2 the files' address.
close_tailscale() {
  local verb=funnel
  [ "$1" = funnel ] || verb=serve
  say "" "Tailscale still leads to the old address. To close it, run (on Linux, with sudo):" "" \
    "  tailscale $verb --https=443 off" \
    "  tailscale $verb --https=${2##*:} off" ""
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
