#!/bin/sh
# Link this repo's files to where they run, so editing here is editing the live copy.
set -eu
here=$(cd "$(dirname "$0")" && pwd)

link() {  # link <target in repo> <place>
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ] && [ ! -L "$2" ]; then
    echo "$2 exists and is not a link; move it away first" >&2
    exit 1
  fi
  ln -sfn "$1" "$2"
  echo "$2 -> $1"
}

for f in "$here"/bin/*; do
  link "$f" "$HOME/.local/bin/$(basename "$f")"
done
for d in "$here"/plugins/*; do
  link "$d" "$HOME/.config/omarchy/plugins/$(basename "$d")"
done
link "$here/wireplumber/no-bluez-midi.conf" "$HOME/.config/wireplumber/wireplumber.conf.d/no-bluez-midi.conf"
