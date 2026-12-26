#!/bin/sh
# Types in every input of the built app and prints how long the letters took. About two minutes.
#   scripts/typing.sh <name> [--much] [--busy] [--only address,chat]
# APP chooses another app. Results go to build/typing/<name>.json. A letter is late after two frames.
set -eu
cd "$(dirname "$0")/.."
name="${1:-typing}"; [ $# -gt 0 ] && shift
out=build/typing
mkdir -p "$out"
port=8127
while nc -z 127.0.0.1 "$port" 2>/dev/null; do port=$((port + 1)); done
python3 Tools/demo/server.py "$port" & server=$!
# macOS starts nothing whose log would lie on another disk, and asks the person before an app writes there, which holds the
# app for as long as nobody answers. So the log and the result are written here first.
said="$(mktemp -d)"
trap 'kill $server 2>/dev/null || true; rm -rf "$said"' EXIT INT TERM
app="$(cd "${APP:-build/Selancar.app}" && pwd)"
rm -f "$out/$name.json" "$out/$name.log"
# Opened as the Finder does it, see bench.sh. The first time macOS checks the app, and `open` may give up before that ends.
open -n -F -o "$said/log" --stderr "$said/log" "$app" --args \
  --type-bench "$said/$name.json" --pages "http://127.0.0.1:$port" "$@" || true
pid=""; tries=0
while [ -z "$pid" ] && [ ! -s "$said/$name.json" ]; do
  tries=$((tries + 1)); [ "$tries" -le 300 ] || { echo "The app did not start."; exit 1; }
  sleep 0.1; pid="$(pgrep -f "MacOS/Selancar --type-bench $said/$name.json" || true)"
done
tries=0
while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; do
  tries=$((tries + 1)); [ "$tries" -le 2400 ] || { kill "$pid"; echo "The app did not end in eight minutes."; exit 1; }
  sleep 0.2
done
cp "$said/log" "$out/$name.log" 2>/dev/null && cat "$out/$name.log"
cp "$said/$name.json" "$out/$name.json"
