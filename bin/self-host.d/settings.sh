# For bin/self-host: the questions, and the settings they end up as in .env.

# ask <question> <the answer so far> <a suggestion> <its option>: the answer goes in $answer.
ask() {
  answer=${2:-$3}
  if interactive; then
    local typed
    read -r -p "$1${answer:+ [$answer]}: " typed || exit 1
    answer=${typed:-$answer}
  elif [ -z "$answer" ] || { [ -z "$2" ] && [ -z "$yes" ]; }; then
    die "This needs an answer: $1" "Add $4${3:+, for example $4 $3}."
  fi
}

# confirm <what will happen>: goes on only after a yes.
confirm() {
  say "$1"
  [ -z "$yes" ] || return 0
  [ -t 0 ] || die "Add --yes to go ahead."
  local typed
  read -r -p "Type yes to go ahead: " typed
  [ "$typed" = yes ] || die "Nothing was changed."
}

# ask_address <question> <its option's value> <the answer so far> <a suggestion> <its option>
ask_address() {
  local given=$2
  while :; do
    if [ -n "$given" ]; then answer=$given; else ask "$1" "$3" "$4" "$5"; fi
    case $answer in
      "" | [.-]* | *[!A-Za-z0-9.-]*) say "\"$answer\" isn't an address. Type only the name or IP address, without http:// or a port." >&2 ;;
      *) return ;;
    esac
    [ -z "$given" ] && interactive || exit 1
  done
}

machine_ip() {
  if on_mac; then
    ipconfig getifaddr "$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')" 2>/dev/null
  else
    hostname -I 2>/dev/null | tr ' ' '\n' | grep -m1 '^[0-9.]*$'
  fi
}

port_taken() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# ask_port <what for> <its option's value> <the port so far> <its service and port> <its option> <a port it can't be>
ask_port() {
  local given=$2 ours free
  ours=$($compose port $4 2>/dev/null)
  answer=${given:-$3}
  while :; do
    case $answer in
      "" | 0* | *[!0-9]* | ??????*) say "\"$answer\" isn't a port number." >&2 ;;
      "$6") say "The server and the files need different ports." >&2 ;;
      *) if [ "$answer" = "${ours##*:}" ] || ! port_taken "$answer"; then return; fi
         say "Port $answer is already in use on this machine." >&2 ;;
    esac
    free=$(($3 + 1))
    while [ "$free" = "$6" ] || port_taken "$free"; do free=$((free + 1)); done
    [ -z "$given" ] || die "Try $5 $free."
    ask "Another port for $1" "" "$free" "$5"
  done
}

# Asks for the way in, the ports and the address, and opens the tunnel if there is one.
# $1 is the file with the answers so far: .env, or a backup's.
ask_settings() {
  local was now
  was=$(https_way "$1")
  if [ -z "$way" ] && interactive && [ "$was" = off ]; then
    say "How will people reach the server?" \
      "  1  From devices on your Tailscale network (https). Nothing is open to the internet." \
      "  2  From anywhere, with Tailscale Funnel (https)" \
      "  3  From anywhere, with a Cloudflare Tunnel and your own domain (https)" \
      "  4  With plain http: on your own network, or over Tailscale, which encrypts it"
    while [ -z "$way" ]; do
      ask "Type 1, 2, 3 or 4" "" "" ""
      case $answer in 1) way=tailscale ;; 2) way=funnel ;; 3) way=cloudflare ;; 4) way=off ;; esac
    done
  fi
  way=${way:-$was}

  port_before=$(setting WX_APP_PORT "$1") storage_port_before=$(setting WX_STORAGE_PORT "$1")
  port_before=${port_before:-4000} storage_port_before=${storage_port_before:-9000}
  ask_port "the server" "$port" "$port_before" "app 4000" --port ""
  port=$answer
  ask_port "files" "$storage_port" "$storage_port_before" "storage 3900" --storage-port "$port"
  storage_port=$answer

  files_url=""
  now=$(setting WX_HOST "$1")
  case $way in
    tailscale | funnel) open_tailscale "$was" "$1" ;;
    cloudflare) open_cloudflare "$was" "$1" ;;
    off)
      [ "$was" = off ] || now=$(setting WX_HOST_BEFORE_HTTPS "$1")
      ask_address "This machine's IP address or name" "$address" "$now" "$(machine_ip)" --address
      address=$answer ;;
    by-hand) address=${address:-$now} ;;
  esac
  # A restored server's old tunnel is on the machine it came from.
  [ -z "$restoring" ] || was=$way
  case $was:$way in
    tailscale:off | tailscale:cloudflare | funnel:off | funnel:cloudflare) close_tailscale "$was" "$(setting STORAGE_PUBLIC_URL "$1")" ;;
    cloudflare:cloudflare) ;;
    cloudflare:*) say "Turn the old tunnel off in Cloudflare's dashboard too (Networking ▸ Tunnels)." ;;
  esac
  # What https off goes back to.
  [ -z "$restoring" ] || was=$(https_way "$1")
  before=$(setting WX_HOST_BEFORE_HTTPS "$1")
  [ "$was" != off ] || before=$now
}

write_settings() {
  set_setting WX_HOST "$address"
  set_setting WX_APP_PORT "$port"
  set_setting WX_STORAGE_PORT "$storage_port"
  case $way in
    by-hand) ;;
    off)
      [ "$(setting WX_SCHEME)" != https ] || set_setting WX_LISTEN ""
      set_setting WX_PORT "$port"
      set_setting WX_SCHEME ""
      set_setting STORAGE_PUBLIC_URL ""
      set_setting CLIENT_IP_HEADER ""
      set_setting WX_HTTPS ""
      set_setting WX_HOST_BEFORE_HTTPS "" ;;
    *)
      set_setting WX_PORT 443
      set_setting WX_SCHEME https
      set_setting STORAGE_PUBLIC_URL "$files_url"
      set_setting WX_LISTEN 127.0.0.1 # so only the tunnel reaches the ports, and CLIENT_IP_HEADER can't be faked
      case $way in
        cloudflare) set_setting CLIENT_IP_HEADER cf-connecting-ip ;;
        *) set_setting CLIENT_IP_HEADER x-forwarded-for ;;
      esac
      set_setting WX_HTTPS "$way"
      set_setting WX_HOST_BEFORE_HTTPS "$before" ;;
  esac
  # The secrets it doesn't have yet.
  [ -n "$(setting SECRET_KEY_BASE)" ] || set_setting SECRET_KEY_BASE "$(openssl rand -base64 48)"
  [ -n "$(setting POSTGRES_PASSWORD)" ] || set_setting POSTGRES_PASSWORD "$(openssl rand -hex 24)"
  [ -n "$(setting STORAGE_ACCESS_KEY_ID)" ] || set_setting STORAGE_ACCESS_KEY_ID "GK$(openssl rand -hex 12)"
  [ -n "$(setting STORAGE_SECRET_ACCESS_KEY)" ] || set_setting STORAGE_SECRET_ACCESS_KEY "$(openssl rand -hex 32)"
}
