# For bin/self-host: test emails and notifications.

# Runs a function in Wx.Release with an email address, which goes in as data (base64), never as
# code. It worked when the server's answer starts with "Sent".
tell_server() {
  local said
  said=$($compose exec -T app /app/bin/wxnderlist rpc "Wx.Release.$1(Base.decode64!(\"$(printf %s "$2" | openssl base64 -A)\"))" </dev/null) ||
    die "The server didn't answer. Run bin/self-host status to see what's wrong."
  say "$said"
  case $said in Sent*) ;; *) return 1 ;; esac
}

# Asks the server something in Wx.Release that needs no argument from outside.
ask_server() { $compose exec -T app /app/bin/wxnderlist rpc "Wx.Release.$1" </dev/null 2>/dev/null; }

test_email() { need_setup; tell_server send_test_email "$1"; }
test_push() { need_setup; tell_server send_test_push "$1"; }
