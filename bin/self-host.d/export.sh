# For bin/self-host: everything here, in the form a server in one container starts from (all-in-one/).

# Writes database.dump, files.tar and secret_key_base in a new folder. Nothing here changes.
export_server() {
  need_setup
  local folder=$1 said
  [ ! -e "$folder" ] || die "$folder is already there. Name a new folder. Nothing was changed."
  running db && running storage || die "The database and storage have to be running. Start them: bin/self-host start"
  mkdir -p "$folder.part" || die "Couldn't make a folder there. Nothing was changed."
  trap 'rm -rf "$folder.part"' EXIT

  say "Saving the database"
  $compose exec -T db pg_dump -U wx -Fc wxnderlist </dev/null > "$folder.part/database.dump" || die "Couldn't save the database. Nothing was made."
  say "Saving the files"
  # What it says goes to its errors; the files come out of it as one tar.
  said=$($compose run --rm --no-deps -T --entrypoint sh app -c '
    /app/bin/wxnderlist eval "Wx.Release.save_files(\"/tmp/export\")" >&2 && tar -C /tmp/export -cf - .' </dev/null 2>&1 > "$folder.part/files.tar") &&
    tar -tf "$folder.part/files.tar" >/dev/null || die "Couldn't save the files. Nothing was made."
  said=$(say "$said" | grep "^files ")
  case $said in
    "files "*" missing 0") ;;
    "files "*) say "$(say "$said" | cut -d ' ' -f 4) of $(say "$said" | cut -d ' ' -f 2) files aren't in storage, or aren't whole, so they aren't in here either." ;;
    *) die "Couldn't save the files. Nothing was made." ;;
  esac
  setting SECRET_KEY_BASE > "$folder.part/secret_key_base" && [ -s "$folder.part/secret_key_base" ] && mv "$folder.part" "$folder" || die "Couldn't finish. Nothing was made."
  trap - EXIT
  say "Everything is in $folder. Keep it private." \
    "To start a server in one container from it: docs/self-hosting.md, \"In one container\"."
  is_stopped || say "This server is still running. What people change here from now on isn't in there." \
    "To move, stop it first, then export to a new folder: bin/self-host stop"
}
