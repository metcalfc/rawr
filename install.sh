#!/bin/bash
# Link (or copy) the rawr Lua actions into your Rex config directory, then
# print the lines to add to init.lua. Safe to run again.
#
#   ./install.sh          symlink, so `git pull` + `rex config reload` updates
#   ./install.sh --copy   copy instead
set -eu

mode="link"
case "${1:-}" in
  "") ;;
  --copy) mode="copy" ;;
  -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
  *) echo "unknown option: $1" >&2; exit 2 ;;
esac

src=$(cd "$(dirname "$0")/lua" && pwd)

if [ -n "${REX_CONFIG:-}" ]; then
  dest=$(dirname "$REX_CONFIG")
  init=$REX_CONFIG
else
  dest=${XDG_CONFIG_HOME:-$HOME/.config}/rex
  init=$dest/init.lua
fi
mkdir -p "$dest"

skipped=0
for file in "$src"/*.lua; do
  name=$(basename "$file")
  target=$dest/$name
  # Replace a link, or a copy of ours (same first line); never someone's own file.
  if [ -e "$target" ] && [ ! -L "$target" ] && [ "$(head -n 1 "$target")" != "$(head -n 1 "$file")" ]; then
    echo "skipping $target: a different file with that name is already there" >&2
    skipped=1
    continue
  fi
  if [ "$mode" = copy ]; then
    rm -f "$target"
    cp "$file" "$target"
  else
    ln -sfn "$file" "$target"
  fi
  echo "$mode $target"
done

if [ "$skipped" = 1 ]; then
  echo >&2
  echo "Some files were skipped, so require() would load those instead. Move them aside and run this again." >&2
  exit 1
fi

cat <<EOF

Add to $init if it is not there yet:

require("files")
require("github")
require("exedev")
rex.bind("cmd+alt+1", "files_open")
rex.bind("cmd+alt+2", "github_pick")
rex.bind("cmd+alt+3", "exedev_pick")
rex.bind("cmd+alt+4", "files_changes")

Then run: rex config reload
EOF
