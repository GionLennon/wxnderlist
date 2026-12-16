# For bin/self-host: who is on the server.

sign_in_link() {
  need_setup
  $compose exec -T app /app/sign-in-link "$1" </dev/null || die "Couldn't make a link. Run bin/self-host status to see what's wrong."
}

# Runs /app/people in the server's container (bin/container-people).
people() { $compose exec -T app /app/people "$@" </dev/null; }

add_person() {
  local options=()
  [ -z "$name" ] || options+=(--name "$name")
  [ -z "$admin" ] || options+=(--admin)
  people add "$1" ${options[@]+"${options[@]}"}
}

remove_person() {
  local answer
  [ -z "$yes" ] || { people remove "$1" --yes; return; }
  # Without --yes it only says what would happen, and fails.
  people remove "$1"
  interactive || return 1
  read -r -p "Type the email address again to remove them: " answer
  [ "$answer" = "$1" ] || die "Nobody was removed."
  people remove "$1" --yes
}
