#!/bin/sh
# Quick check: compiles the app for this Mac and keeps the layers apart.
#   scripts/check.sh             both
#   scripts/check.sh --layers    only the layers, without compiling
#   scripts/check.sh --scripts   the scripts, and that every test belongs to a group
set -eu
[ -n "${SELANCAR_GENTLE:-}" ] || exec "$(dirname "$0")/gently.sh" "$0" "$@"
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
if [ "${1:-}" = "--scripts" ]; then
  for script in scripts/*.sh scripts/*/*.sh core/scripts/*.sh; do bash -n "$script"; done
  # Compiles in memory only, so nothing is written beside them.
  python3 -c 'import sys
for path in sys.argv[1:]: compile(open(path).read(), path, "exec")' scripts/*.py scripts/*/*.py Tools/demo/*.py
  # These only read, so they run at once. A check added here must not write what another one reads.
  said="$(mktemp -d)"
  trap 'rm -rf "$said"' EXIT
  python3 -B scripts/testing/run.py --check-map >"$said/1" 2>&1 & one=$!
  python3 -B scripts/gallery.py --check >"$said/2" 2>&1 & two=$!
  python3 -B scripts/languages.py --check >"$said/3" 2>&1 & three=$!
  python3 -B scripts/testing/test_run.py >"$said/4" 2>&1 & four=$!
  python3 -B scripts/chromium/test_fit.py >"$said/5" 2>&1 & five=$!
  python3 -B scripts/licenses.py --check >"$said/6" 2>&1 & six=$!
  python3 -B scripts/testing/test_gallery.py >"$said/7" 2>&1 & seven=$!
  python3 -B scripts/testing/test_counts.py >"$said/8" 2>&1 & eight=$!
  # The counter in front of our downloads. Only this needs Node.
  if command -v node >/dev/null; then node --test counter/*.test.js website-old/*.test.js; else echo "NOT RUN, because Node is missing: node --test counter/*.test.js"; fi >"$said/9" 2>&1 & nine=$!
  failed=0
  for check in $one $two $three $four $five $six $seven $eight $nine; do wait "$check" || failed=1; done
  cat "$said"/*
  exit "$failed"
fi
if grep -rln "import WebKit" Sources | grep -v "^Sources/SelancarWebKit/"; then
  fail "Only SelancarWebKit may import WebKit."
fi
if grep -rln "import CSelancarBridge" Sources | grep -v "^Sources/SelancarChromium/"; then
  fail "Only SelancarChromium may talk to Chromium."
fi
if grep -rniE "nsview|nswindow|cocoa|appkit" chromium/selancar --include='*.h' --include='*.cc' | grep -vE "native\.h|//"; then
  fail "Mac code in the bridge belongs in native_mac.mm."
fi
if grep -rnE "WaitableEvent|RunLoop|Semaphore|\.wait\(\)|DispatchQueue\.main\.sync|ScopedAllowBlocking" chromium/selancar Sources/SelancarChromium; then
  fail "A call to Chromium must not wait on the main thread. Use a callback."
fi
if grep -rlE "import (AppKit|SwiftUI|WebKit)" Sources/SelancarCore; then
  fail "SelancarCore must stay free of interface frameworks."
fi
if grep -rnE "\.onHover\b" Sources/Selancar --include='*.swift' | grep -v "Shell/PointerWatch.swift:"; then
  fail "Use .pointed instead of .onHover, so that nothing lights up below something else."
fi
if grep -rnE "stage\??\.addSubview\(" Sources/Selancar --include='*.swift' | grep -v "backstage\."; then
  fail "Put it on a layer of the window with stage.place(view, on:), see StageLayers.swift."
fi
if grep -rlE "NSTrackingArea\($|NSTrackingArea\([a-z]" Sources/Selancar --include='*.swift' \
  | grep -vE "Shell/(PointerWatch|HoverLabels|SidebarViews|Toolbar)\.swift|Drawings/DiagramBox\.swift|Media/FloatingVideo\.swift"; then
  fail "Use PointerWatch instead of an own NSTrackingArea, so that it knows when something lies over it."
fi
[ "${1:-}" = "--layers" ] && exit 0
scripts/core.sh
scripts/swift.sh
