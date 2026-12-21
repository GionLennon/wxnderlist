# For bin/self-host: getting the newest version, with git or without it.

newest=https://github.com/myobie/wxnderlist/archive/refs/heads/main.tar.gz

# The folder came from `git clone`. Otherwise it was downloaded (a Synology has no git).
with_git() { [ -e .git ]; }

# Which version this is: a commit. Empty when nothing says.
version() {
  if with_git; then git rev-parse --short HEAD 2>/dev/null; else cat .version 2>/dev/null; fi
}

update() {
  need_setup
  not_stopped
  if [ -n "$undo" ]; then undo_update; return; fi
  local before
  before=$(version)
  backup ""
  if with_git; then
    run git pull --ff-only || die "Couldn't get the newest version. The server is still running the old one."
  else
    download_newest
  fi
  run_long $compose build $(version_for_build) || {
    say "" "The new version couldn't be built. The server is still running the old one."
    if with_git; then
      say_go_back "$before"
    else
      put_back || exit 1
      say "The old version's files are back in this folder too. Your data hasn't changed." "To try again later: bin/self-host update"
    fi
    exit 1
  }
  run_long $compose up -d --wait || {
    say "" "The new version didn't start. Its log may say why:" "  $compose logs --tail 50 app"
    say_go_back "$before"
    exit 1
  }
  say ""
  status
}

# After an update that failed. $1 is the version from before.
say_go_back() {
  say "Your data is still here. The backup from before the update is $made." \
    "To go back to the version from before:"
  if with_git; then say "  git checkout $1" "  bin/self-host setup --yes"; else say "  bin/self-host update --undo"; fi
  say "If that doesn't start either, restore that backup on another machine, with version ${1:-from before} there too."
  if with_git; then say "To update again later: git checkout main, then bin/self-host update"; else say "To update again later: bin/self-host update"; fi
}

undo_update() {
  ! with_git || die "This folder came from git, so use git to go back: git checkout <version>, then bin/self-host setup --yes"
  [ -d .before-update ] || die "There's no version from before an update here. Nothing was changed."
  put_back || exit 1
  say "The files of the version from before are back in this folder."
  build
  start
  say ""
  status
}

# Without git: downloads the newest version and puts its files in this folder. What it replaces
# goes to .before-update. Everything else stays: .env, the backups, and files of your own.
download_newest() {
  local name new=.update/new
  rm -rf .update && mkdir -p "$new" || die "Couldn't make a folder for the new version. Nothing was changed."
  say "Getting the newest version from $newest"
  # Readable by everyone, as git makes them: the server in the container isn't root.
  curl -fsSL -o .update/new.tar.gz "$newest" && (umask 022 && tar -xzf .update/new.tar.gz -C "$new" --strip-components 1) &&
    [ -f "$new/compose.yaml" ] && [ -f "$new/Dockerfile" ] && [ -f "$new/bin/self-host" ] && [ -d "$new/server" ] || {
    rm -rf .update
    die "Couldn't get the newest version. The server is still running the old one."
  }
  # GitHub writes the commit at the start of the file.
  gzip -dc .update/new.tar.gz 2>/dev/null | head -c 2048 | tr '\0' '\n' | sed -n 's/^.*comment=\([0-9a-f]\{7\}\)[0-9a-f]*$/\1/p' | head -n 1 > "$new/.version"
  rm -rf .before-update && mkdir .before-update || die "Couldn't keep the old version. Nothing was changed."
  for name in $(ls -A "$new"); do
    # Never in a download. Whatever it says, these are this server's own.
    case $name in .env | backups | .stopped | .restoring | .git | .update | .before-update) continue ;; esac
    { [ ! -e "$name" ] || mv "$name" ".before-update/$name"; } && mv "$new/$name" "$name" || {
      put_back
      die "Couldn't replace $name. The server is still running the old version."
    }
    say "$name" >> .before-update/.replaced
  done
  rm -rf .update
}

# Undoes download_newest: the new version's files go, and the ones from before come back.
put_back() {
  local name
  for name in $(cat .before-update/.replaced 2>/dev/null); do
    [ ! -e "$name" ] || rm -rf "./${name:?}"
  done
  for name in $(ls -A .before-update); do
    [ "$name" != .replaced ] || continue
    mv ".before-update/$name" "./$name" || { say "Couldn't put $name back. It's in $PWD/.before-update." >&2; return 1; }
  done
  rm -rf .before-update
}
