#!/bin/sh
# Makes everything a release needs: a signed and notarized app, a dmg, updates from older versions and the feed.
#   scripts/release.sh --dry-run     without any account, to practice and to test
#   scripts/release.sh               the real one
#
# It never uploads anything. The result lies in build/release/, and docs/releasing.md says what to do with it.
#
# The real one needs these. Nothing of it belongs into the repository:
#   NUA_VERSION          such as 0.2.0
#   NUA_SIGN_IDENTITY    "Developer ID Application: Name (TEAM)", as `security find-identity -v -p codesigning` shows
#   NUA_NOTARY_PROFILE   the name given to `xcrun notarytool store-credentials`, or instead a key of App Store Connect:
#     NUA_NOTARY_KEY, NUA_NOTARY_KEY_ID and NUA_NOTARY_ISSUER, the file and the two ids that belong to it
#   NUA_SAFE_BROWSING_KEY  Google's key for its list of dangerous sites
#   NUA_KEY_FILE         the private key for updates, from scripts/update-key.swift
#   NUA_UPDATE_KEY       the public key that belongs to it
#   NUA_FEED_URL         https address of appcast.xml
#   NUA_DOWNLOADS_URL    https address of the folder with the dmg files
# Optional:
#   NUA_BUILD            a number that always grows. By default the number of commits
#   NUA_OLD_RELEASES     folder with the dmg files of older versions, for small updates from them
#   NUA_CHROMIUM         arm64 or x64: with our Chromium inside, which has to be built before. Each needs its own feed
#   NUA_APP              an app that is built already, to try only the steps after building
set -eu
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
step() { echo "== $1"; }
unset NUA_TAKES_OPTIONS

out=build/release
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
case "${1:-}" in
--dry-run)
  dry=yes
  : "${NUA_VERSION:=0.0.0}"
  NUA_SIGN_IDENTITY=-
  # Made for this run, and gone with it. ".invalid" can never be a real address.
  NUA_KEY_FILE="$work/key"
  NUA_UPDATE_KEY="$(swift scripts/update-key.swift "$NUA_KEY_FILE")"
  NUA_FEED_URL=https://updates.nua.invalid/appcast.xml
  NUA_DOWNLOADS_URL=https://updates.nua.invalid
  ;;
"")
  dry=no
  [ -n "${NUA_NOTARY_KEY:-}" ] || : "${NUA_NOTARY_PROFILE:?is missing, and NUA_NOTARY_KEY too. To practice without an account: scripts/release.sh --dry-run}"
  for name in VERSION SIGN_IDENTITY SAFE_BROWSING_KEY KEY_FILE UPDATE_KEY FEED_URL DOWNLOADS_URL; do
    eval "value=\${NUA_$name:-}"
    [ -n "$value" ] || fail "NUA_$name is missing. To practice without an account: scripts/release.sh --dry-run"
  done
  case "$NUA_FEED_URL $NUA_DOWNLOADS_URL" in
  https://*" "https://*) ;;
  *) fail "Updates may only come over https." ;;
  esac
  [ -f "$NUA_KEY_FILE" ] || fail "There is no key at NUA_KEY_FILE."
  case "$(cd "$(dirname "$NUA_KEY_FILE")" && pwd)/" in "$PWD"/*) fail "The private key must not lie in the repository." ;; esac
  [ -z "$(git status --porcelain)" ] || fail "There are changes that are not committed."
  ;;
*) fail "Unknown option $1" ;;
esac
echo "$NUA_VERSION" | grep -Eq '^[0-9]+\.[0-9]+(\.[0-9]+)?$' || fail "NUA_VERSION should look like 0.2.0."
: "${NUA_BUILD:=$(git rev-list --count HEAD)}"
export NUA_VERSION NUA_BUILD NUA_SIGN_IDENTITY NUA_UPDATE_KEY NUA_FEED_URL

notarize() {
  if [ "$dry" = yes ]; then echo "skipped: notarizing $(basename "$1") needs the Apple Developer account"; return; fi
  if [ -n "${NUA_NOTARY_KEY:-}" ]; then
    set -- "$1" --key "$NUA_NOTARY_KEY" --key-id "$NUA_NOTARY_KEY_ID" --issuer "$NUA_NOTARY_ISSUER"
  else
    set -- "$1" --keychain-profile "$NUA_NOTARY_PROFILE"
  fi
  # It ends well also when Apple says no, so its word is looked at.
  xcrun notarytool submit "$@" --wait | tee "$work/notarized"
  grep -q "status: Accepted" "$work/notarized" || fail "Apple did not notarize $(basename "$1")."
}

step "Build and sign $NUA_VERSION ($NUA_BUILD)"
if [ -n "${NUA_APP:-}" ] && [ "$dry" = yes ]; then
  ditto "$NUA_APP" "$work/Nua.app"
  for fact in "CFBundleShortVersionString $NUA_VERSION" "CFBundleVersion $NUA_BUILD" \
    "SUFeedURL $NUA_FEED_URL" "SUPublicEDKey $NUA_UPDATE_KEY"; do
    plutil -replace "${fact%% *}" -string "${fact#* }" "$work/Nua.app/Contents/Info.plist"
  done
  scripts/sign.sh "$work/Nua.app"
else
  # Our Chromium for Intel needs the app for Intel too. It is not made for now.
  if [ "${NUA_CHROMIUM:-}" = x64 ]; then scripts/build.sh --universal; else scripts/build.sh; fi
  built=build/Nua.app
  if [ -n "${NUA_CHROMIUM:-}" ]; then
    # It works with a home folder of its own, where the signing identity is not found. So signing comes after it.
    NUA_SIGN_IDENTITY=- scripts/chromium/bundle.sh "$NUA_CHROMIUM"
    built="build/chromium-$NUA_CHROMIUM/Nua.app"
  fi
  ditto "$built" "$work/Nua.app"
  scripts/sign.sh "$work/Nua.app"
fi
app="$work/Nua.app"
# One that does what its starter says is only for our own checks.
if [ "$dry" = no ] && plutil -extract NuaTakesOptions raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
  fail "This app takes options of whoever starts it."
fi
# Without it everybody who updates would lose what they allowed with Always Here.
if [ "$dry" = no ] && [ ! -f "$app/Contents/embedded.provisionprofile" ]; then
  echo "error: Apple's profile is missing or does not fit the certificate. See docs/releasing.md." >&2; exit 1
fi

step "Notarize the app"
if [ "$dry" = no ]; then ditto -c -k --keepParent "$app" "$work/Nua.zip"; fi
notarize "$work/Nua.zip"
if [ "$dry" = no ]; then
  # So it also opens without the internet.
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose "$app"
fi

step "Make the dmg"
name="Nua-$NUA_VERSION${NUA_CHROMIUM:+-$NUA_CHROMIUM}.dmg"
mkdir "$work/feed" "$work/home"
scripts/dmg/make.sh "$app" "$work/feed/$name"
rm -rf "$app"
if [ "$dry" = no ]; then
  codesign --sign "$NUA_SIGN_IDENTITY" --timestamp "$work/feed/$name"
  notarize "$work/feed/$name"
  xcrun stapler staple "$work/feed/$name"
fi

step "Make the feed, and small updates from older versions"
if [ -n "${NUA_OLD_RELEASES:-}" ]; then cp "$NUA_OLD_RELEASES"/*.dmg "$work/feed/"; fi
# The folder in the middle has the name of the checkout.
tools="$(ls -d .build/artifacts/*/Sparkle/bin)"
# It keeps unpacked copies of every version in Library/Caches. Here they go with the rest of the working folder.
CFFIXED_USER_HOME="$work/home" "$tools/generate_appcast" --ed-key-file "$NUA_KEY_FILE" --download-url-prefix "${NUA_DOWNLOADS_URL%/}/" \
  --maximum-deltas 3 "$work/feed"

step "Check"
"$tools/sign_update" --ed-key-file "$NUA_KEY_FILE" --verify "$work/feed/appcast.xml"
grep -q "<sparkle:version>$NUA_BUILD</sparkle:version>" "$work/feed/appcast.xml" || fail "The feed does not name this version."
hdiutil verify -quiet "$work/feed/$name"
# What people drag out of it is still what was signed.
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/seen" "$work/feed/$name"
sealed=no; if codesign --verify --deep --strict "$work/seen/Nua.app"; then sealed=yes; fi
hdiutil detach -quiet "$work/seen"
[ "$sealed" = yes ] || fail "The app in the dmg is not as it was signed."
rm -rf "$out"
mkdir -p "$out"
cp "$work/feed/$name" "$work/feed/appcast.xml" "$out/"
find "$work/feed" -maxdepth 1 -name "*.delta" -exec cp {} "$out/" \;
(cd "$out" && for file in *.dmg; do shasum -a 256 "$file"; done >SHA256SUMS)

ls -lh "$out" | tail -n +2 | awk '{ print "   " $5 "  " $9 }'
if [ "$dry" = yes ]; then
  echo "A dry run: it is not notarized, its key is gone, and its addresses do not exist. Do not give it to anyone."
else
  echo "Nothing was uploaded. docs/releasing.md says what comes next."
fi
