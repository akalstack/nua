#!/bin/bash
# Makes the disk image with its window: scripts/dmg/make.sh <Selancar.app> <file.dmg>
# It needs no screen and no Finder. The tools come once, with fixed versions and their checksums.
set -euo pipefail
cd "$(dirname "$0")/../.."
app="$1" out="$2" here=scripts/dmg tools=.build/dmg-tools
[ "$(basename "$app")" = Selancar.app ] || { echo "error: the app has to be called Selancar.app" >&2; exit 1; }
if ! cmp -s "$here/tools.txt" "$tools/tools.txt"; then
  rm -rf "$tools"
  /usr/bin/python3 -m venv "$tools"
  "$tools/bin/python3" -m pip install --quiet --disable-pip-version-check --no-deps --only-binary :all: --require-hashes -r "$here/tools.txt"
  cp "$here/tools.txt" "$tools/tools.txt"
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for scale in 1 2; do swift "$here/picture.swift" 660 420 "$scale" "$work/$scale.png"; done
# Both sizes in one file, as Finder wants them.
tiffutil -cathidpicheck "$work/1.png" "$work/2.png" -out "$work/ground.tiff" 2>/dev/null
rm -f "$out"
"$tools/bin/python3" -m dmgbuild -s "$here/settings.py" -D app="$(cd "$(dirname "$app")" && pwd)/Selancar.app" \
  -D picture="$work/ground.tiff" Selancar "$out" >"$work/log" 2>&1 || { cat "$work/log" >&2; exit 1; }
