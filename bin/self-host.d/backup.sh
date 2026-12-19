# For bin/self-host: backing up. The server and storage keep running during a backup.

backup() {
  need_setup
  local folder=${1:-$PWD/backups} name=wx-$(date +%Y-%m-%d-%H%M%S) storage_container made_folder=""
  part=$folder/$name.part
  [ -d "$folder" ] || made_folder=1
  mkdir -p "$part" || die "Couldn't make a folder in $folder. There's no new backup."
  trap 'rm -rf "$part"' EXIT

  # The database first: every file it names is in storage by then.
  say "Saving the database"
  $compose exec -T db pg_dump -U wx -Fc wxnderlist </dev/null > "$part/database.dump" &&
    $compose exec -T db pg_restore --list < "$part/database.dump" >/dev/null ||
    die "Couldn't save the database. There's no new backup. Run bin/self-host status to see what's wrong."

  say "Saving the files"
  storage_container=$($compose ps -q storage)
  $compose exec -T -e RUST_LOG=error storage /garage meta snapshot </dev/null >/dev/null &&
    in_storage "$storage_container" "$save_files" </dev/null > "$part/files.tgz" &&
    gzip -t "$part/files.tgz" ||
    die "Couldn't save the files. There's no new backup. Run bin/self-host status to see what's wrong."

  cp .env "$part/env" && checksums "$part" > "$part/checksums" && mv "$part" "$folder/$name" || die "Couldn't finish the backup. There's no new backup."
  trap - EXIT
  # Made by root (from cron), it still belongs to whoever set the server up.
  if [ "$(id -u)" = 0 ] && ! on_mac; then
    chown -R --reference=.env "$folder/$name"
    [ -z "$made_folder" ] || chown --reference=.env "$folder"
  fi
  made=$folder/$name
  # For status and the admins' page: when, and how big. The backup is fine without it.
  is_stopped || ask_server "backup_made($(cat "$folder/$name"/* | wc -c | tr -d ' '))" >/dev/null ||
    say "Couldn't tell the server about this backup, so bin/self-host status won't show it." >&2
  say "The backup is $folder/$name." \
    "Keep it private. It holds everyone's lists and files, and the server's passwords." \
    "Copy it to another machine. If this machine breaks, what's only here is gone."
  [ -z "$nightly" ] || keep=${keep:-14}
  [ -z "$keep" ] || delete_old_backups "$folder"
  [ -z "$nightly" ] || every_night "$folder"
}

# Adds the nightly backup to cron, and keeps every other line there. It's root's cron when
# Docker needs sudo. The backups still belong to whoever set the server up.
every_night() {
  local crontab=crontab line script="$PWD/bin/self-host"
  local docker_as_root=""
  [ "${docker%% *}" != sudo ] || crontab="sudo crontab" docker_as_root=1
  [ "$(id -u)" != 0 ] || docker_as_root=1
  case $PWD$1 in *[\'%]*) die "The backup is made, but cron can't use a folder with ' or % in its name." ;; esac
  line="0 3 * * * '$script' backup '$1' --keep $keep > '$PWD/backup.log' 2>&1"
  # A Synology has no crontab, but a scheduler of its own.
  command -v crontab >/dev/null || die "The backup is made, but the nightly ones aren't set up: this machine has no crontab command." \
    "If it has its own scheduler (Task Scheduler on a Synology), run this there every night${docker_as_root:+, as root}:" \
    "  '$script' backup '$1' --keep $keep > '$PWD/backup.log' 2>&1" \
    "Otherwise install cron (sudo apt install -y cron on Ubuntu), then run this again."
  { $crontab -l 2>/dev/null | grep -vF -e "'$script' backup"; say "$line"; } | $crontab - || die "The backup is made, but cron didn't take the nightly one."
  say "" "From now on there's a backup every night at 3:00 ($(date +%Z), this machine's time zone)." \
    "It keeps the last $keep in that folder. This line is in $([ "$crontab" = crontab ] && echo your || echo "root's") crontab:" "  $line" \
    "bin/self-host status says when the last backup was, and warns when it's more than a week old."
}

# Runs in Postgres's image (storage's own has no shell), with storage's volume.
#
# The snapshot is Garage's own copy of its metadata, whole while it's running. It goes in the
# backup as db.sqlite, in place of the live one. Garage writes a block of a file once, under its
# hash, and deletes it no sooner than 10 minutes after the file was deleted. So a block that
# disappears while tar runs belongs to a deleted file. tar says 1 for that, and 2 for an error.
save_files='
  snapshot=$(ls -d meta/snapshots/* | tail -1)
  [ -f "$snapshot/db.sqlite" ] || exit 1
  tar cz --warning=no-file-changed --warning=no-file-removed --exclude="*.tmp*" \
    --transform="s,^$snapshot/,meta/," \
    "$snapshot/db.sqlite" meta/node_key meta/node_key.pub meta/cluster_layout meta/data_layout data
  result=$?
  rm -r "$snapshot"
  [ $result -le 1 ]'

in_storage() {
  $docker run --rm -i --name "$(project)-files-$$" --volumes-from "$1" --workdir /var/lib/garage --entrypoint sh "$(sed -n 's/^ *image: \(postgres:.*\)/\1/p' compose.yaml)" -c "$2"
}

checksums() { (cd "$1" && openssl dgst -r -sha256 database.dump files.tgz env); }

# Only whole backups this script made in the folder, the oldest first (their names sort by date).
delete_old_backups() {
  local all old count
  all=$(cd "$1" && ls -d wx-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]/checksums 2>/dev/null)
  count=$(($(say "$all" | wc -l) - keep))
  [ "$count" -gt 0 ] || return 0
  for old in $(say "$all" | head -n "$count"); do
    old=$1/${old%/checksums}
    rm -rf "$old" && say "Deleted the old backup $old."
  done
}
