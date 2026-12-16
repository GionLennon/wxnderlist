# For bin/self-host: is it working, and where.

# The address people use, from .env. Nothing when it isn't set up.
public_url() {
  local host scheme port
  host=$(setting WX_HOST) scheme=$(setting WX_SCHEME) port=$(setting WX_PORT)
  scheme=${scheme:-http} port=${port:-4000}
  case $scheme:$port in https:443 | http:80) port="" ;; esac
  [ -z "$host" ] || say "$scheme://$host${port:+:$port}"
}

# answers <address> <server or storage>: whether it answers there.
answers() {
  case $2 in
    server) case $(curl -s -m 10 "$1/_health") in OK*) ;; *) return 1 ;; esac ;;
    # Storage refuses a request without a key. That means it's working.
    storage) case $(curl -s -m 10 "$1/") in *AccessDenied*) ;; *) return 1 ;; esac ;;
  esac
}

# A new https address can take a minute or two to work. Waits for both, up to two minutes.
wait_for_https() {
  local tries=24 files_url
  files_url=$(setting STORAGE_PUBLIC_URL)
  case $(public_url) in https://*) ;; *) return ;; esac
  until answers "$(public_url)" server && answers "$files_url" storage; do
    [ $tries != 24 ] || say "Waiting for the https address to work. This can take two minutes."
    tries=$((tries - 1))
    [ $tries -gt 0 ] || return
    sleep "${WX_WAIT:-5}"
  done
}

status() {
  need_setup
  local url files_url https local_address app_port files_port server=OK storage=OK problem="" try="" broken="" email_on="not set up" push_on="not set up" backup
  if is_stopped; then
    say "Wxnderlist is stopped. It was stopped on purpose, with bin/self-host stop." \
      "The database and the files are still here, and bin/self-host backup works." \
      "To start it: bin/self-host start" "If you moved it to another machine, don't start it here."
    return 1
  fi
  url=$(public_url) https=$(https_way .env)
  app_port=$(setting WX_APP_PORT) files_port=$(setting WX_STORAGE_PORT) local_address=$(setting WX_LISTEN)
  app_port=${app_port:-4000} files_port=${files_port:-9000}
  case $local_address in "" | 0.0.0.0) local_address=127.0.0.1 ;; esac
  files_url=$(setting STORAGE_PUBLIC_URL) files_url=${files_url:-http://$(setting WX_HOST):$files_port}
  [ -z "$(setting POSTMARK_API_KEY)$(setting CLOUDFLARE_EMAIL_TOKEN)$(setting SMTP_HOST)" ] || email_on=on
  [ -z "$(setting APNS_KEY)$(setting APNS_KEY_PATH)" ] || push_on=on

  # At the addresses people use.
  if ! answers "$files_url" storage; then
    storage="not answering at $files_url" problem="Storage isn't answering at its address, so files don't work."
  fi
  if ! answers "$url" server; then
    server="not answering at $url"
    problem=${problem:+"The server and storage aren't answering at their addresses."}
    problem=${problem:-"The server isn't answering at its address."}
  fi
  if [ -n "$problem" ]; then
    case $https in
      off) try="Is $(setting WX_HOST) this machine's address? Is a firewall blocking ports $app_port and $files_port?" ;;
      funnel) try="A new address can take a few minutes to work. Look at the tunnel:
  tailscale funnel status
Open it again:
  bin/self-host https funnel" ;;
      tailscale) try="Is Tailscale on? Look at what it shares:
  tailscale serve status
Share it again:
  bin/self-host https tailscale" ;;
      cloudflare) try="Look at the tunnel in Cloudflare's dashboard (Networking ▸ Tunnels), or on this machine:
  sudo systemctl status cloudflared" ;;
      *) try="Look at what handles HTTPS on this machine." ;;
    esac
    # On this machine. When it doesn't answer here either, that's the problem.
    answers "http://$local_address:$files_port" storage || { storage="not working" broken=storage problem="Storage isn't working, so files don't work."; }
    answers "http://$local_address:$app_port" server || { server="not working" broken=app problem="The server isn't working."; }
    running db || { broken=db problem="The database isn't running, so the server isn't working."; }
    [ -z "$broken" ] || try="Start it:
  $compose up -d --wait
If that doesn't help, look at its log:
  $compose logs --tail 50 $broken"
  fi

  say "${problem:-Wxnderlist is running.}" "  Server    $server" "  Storage   $storage"
  case $https in
    funnel) say "  HTTPS     Tailscale Funnel" ;;
    tailscale) say "  HTTPS     Only on your Tailscale network" ;;
    cloudflare) say "  HTTPS     Cloudflare Tunnel" ;;
    by-hand) say "  HTTPS     set up by hand" ;;
  esac
  say "  Email     $email_on" "  Push      $push_on"
  if [ -z "$problem" ]; then
    backup=$(ask_server "last_backup()")
    [ -z "$backup" ] || say "$backup" | sed '1s/^/  Backup    /'
  fi
  say ""
  if [ -n "$problem" ]; then
    say "$try" "Then run bin/self-host status again."
    return 1
  fi
  say "Address: $url"
  [ "$https" != tailscale ] || say "It opens only on devices with Tailscale on. Turn it on on your phone too."
  say "" \
    "Web             Open the address." \
    "iPhone and Mac  On the sign-in screen: Use another server…, then type the address." \
    "wx              wx login -p me --server $url --email you@example.com" \
    "An agent        wx login -p helper --agent Helper --server $url" "" \
    "To add someone: bin/self-host add friend@example.com"
  # Says so when nobody here can manage people yet.
  people check
}

# After the address changed from $1: what to do on devices that are signed in.
say_moved() {
  [ -n "$1" ] && [ "$1" != "$(public_url)" ] || return 0
  say "The address was $1. Now it's $(public_url)." \
    "Devices that are signed in still use the old address, so they don't sync any more." \
    "Sign in again on each of them. Changes a device hasn't synced are lost when you do." \
    "  iPhone and Mac  Settings ▸ Account ▸ Sign In to Another Server…" \
    "  Web and wx      as on a new device" ""
}
