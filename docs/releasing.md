# Releasing Selancar

0.1.0 is out since 2026-12-30. What was checked and published, and how to take it back, is in [release-0.1.0.md](release-0.1.0.md). `scripts/release.sh` prepares a release and never uploads one. Publishing needs the owner's yes each time.

## Practice, without any account

```sh
make release                                        # the same as scripts/release.sh --dry-run
SELANCAR_APP=build/Selancar.app make release        # quicker: uses the app that is built already
scripts/try-update.sh                               # version A becomes B on this Mac, and refuses wrong files
```

Both work with a signing key that exists only while they run. The result of a dry run lies in `build/release/`. Do not give it to anyone.

## Once, before the first release

These need the owner.

1. **Apple Developer account.** Create a "Developer ID Application" certificate in it. `security find-identity -v -p codesigning` then shows its name.
2. **Notarization.** Either a key of App Store Connect in a file, as below, or `xcrun notarytool store-credentials selancar`, which asks for the account and keeps it in the Keychain under that name. Then `SELANCAR_NOTARY_PROFILE=selancar` takes the place of the three lines with `NOTARY`.
3. **The key for updates.** Every Selancar only accepts updates signed with it.
   ```sh
   swift scripts/update-key.swift ~/somewhere-safe/selancar-update-key   # prints the public key
   ```
   Keep the file outside the repository, with a copy in a second safe place. **If it is lost,** older versions can only be updated by hand. **If it is stolen,** somebody could sign an update, though they would also need a place in our feed.
   The real one was made on 2026-12-24. Its public half is `sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4=`. Never make another one after the first release.
4. **An address** for the feed and the files. It is `https://selancar-downloads.akalstack.com/`, a store on Cloudflare (R2) named `selancar-downloads`. It must never change, because every installed Selancar asks there. The website is at `https://selancar.akalstack.com`.

## Every release

```sh
export SELANCAR_VERSION=0.1.2
export SELANCAR_CHROMIUM=arm64                      # with our Chromium
export SELANCAR_NOTARY_KEY=~/somewhere-safe/AuthKey.p8
export SELANCAR_NOTARY_KEY_ID=...
export SELANCAR_NOTARY_ISSUER=...
export SELANCAR_KEY_FILE=~/somewhere-safe/selancar-update-key
export SELANCAR_UPDATE_KEY="sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4="
export SELANCAR_FEED_URL=https://selancar-downloads.akalstack.com/appcast.xml
export SELANCAR_DOWNLOADS_URL=https://selancar-downloads.akalstack.com/
export SELANCAR_SAFE_BROWSING_KEY="$(cat ~/.ramu-signing/selancar/safe-browsing-key)"    # never in the repository
export SELANCAR_OLD_RELEASES=~/selancar-releases    # the dmg files of the last three versions, not for the first one
scripts/with-signature.sh scripts/release.sh        # with the certificate, which is in a keychain only meanwhile
```

The commit has to be clean. The app and the dmg go to Apple's notary service and to nobody else. The result lies in `build/release/`.

### Checklist

- [ ] The app contains **no player of its own for H.264, AAC and HEVC**: `scripts/chromium/codecs.sh` passes for each built Chromium
- [ ] The newest **Chromium security release** is in it (see below)
- [ ] The build did **not** say that it cannot warn of dangerous sites, and Google's test pages are stopped: `make test ONLY=engine/dangerous` with a build for this Mac that has the key. The one that `scripts/release.sh` leaves in `build/` takes no orders from a check. A new folder needs about 100 seconds until it has the list
- [ ] `make build`, `make test-all FORCE=1`, the whole engine check and `make try-update` pass **on a Mac of ours**, on exactly the commit of the release. A green mark on GitHub does not count: nothing there runs on a Mac by itself
- [ ] CHANGELOG names the version and says what changed in plain words
- [ ] `docs/DEFERRED.md` and "What does not work yet" on the website are still true
- [ ] `website/privacy.html` still lists every connection the app makes, and says what `counter/` counts
- [ ] `scripts/release.sh` ends without an error
- [ ] The Gallery's list is signed again when `gallery/` changed, and is ready in `build/gallery/`
- [ ] The dmg opens on **another Mac**, downloaded with a browser, without a warning from macOS
- [ ] The version before updates to it, with its tabs back. Take both apps out of their dmg: `SELANCAR_OLD_APP=<the old one> SELANCAR_APP=<the new one> scripts/try-update.sh`
- [ ] A Mac with Apple silicon starts it. Intel may follow, and needs a real Intel Mac to try it on first
- [ ] Publish it, see below, and keep the dmg for the next release

### Publish

Only with the owner's yes. The files first and `appcast.xml` last, because the feed must not name a file that does not exist yet. One file can have up to 300 MB.

```sh
v=0.1.2
cd build/release
wrangler r2 object put selancar-downloads/Selancar-$v-arm64.dmg --file Selancar-$v-arm64.dmg --content-type application/x-apple-diskimage --remote
curl -sI "https://selancar-downloads.akalstack.com/Selancar-$v-arm64.dmg?check" | head -1    # has to say 200
for f in *.delta; do                                  # small updates from older versions, which the feed names too
  wrangler r2 object put "selancar-downloads/$f" --file "$f" --content-type application/octet-stream --remote
done
wrangler r2 object put selancar-downloads/appcast.xml --file appcast.xml --content-type application/xml --remote
cd ../..

git tag -a v$v -m "Selancar $v" <the commit the app was built from>
git push origin v$v
gh release create v$v build/release/Selancar-$v-arm64.dmg --prerelease --title "Selancar $v" --notes-file <its part of CHANGELOG.md>
```

Then put the link into the website and deploy it, see [its README](../website/README.md#the-download).

### The counter

Online since 2026-12-30, see [what was looked at](release-0.1.0.md#the-counter). Again only when `counter/` changed. Only with the owner's yes. **The website goes online first**, because its privacy page says what is counted. People load files while it is changed: look at everything below right after the deploy, and take it back at once when anything differs.

```sh
node --test counter/                                                   # what is written down, pieces, and a counter that fails
cd counter
WRANGLER_SEND_METRICS=false wrangler deploy --dry-run                  # only checks
WRANGLER_SEND_METRICS=false wrangler deploy
cd ..
```

1. In Cloudflare's dashboard, look that **Fail open** is on for both routes of `selancar-counter`. A deploy can take it away. Without a paid plan a Worker runs 100,000 times a day. After that the files are then served without being counted, and not refused.
2. Look whether everything is still served. Cloudflare does not describe a Worker in front of an address that belongs to a bucket. It worked on 2026-12-30, and has to be looked at right away each time:

   ```sh
   at=https://selancar-downloads.akalstack.com
   curl -s "$at/appcast.xml?check" | cmp - build/release/appcast.xml                                      # has to say nothing
   curl -s "$at/Selancar-$v-arm64.dmg?check" | cmp - build/release/Selancar-$v-arm64.dmg                   # has to say nothing
   curl -s -r 1000-1999 -o /dev/null -w '%{http_code} %{size_download}\n' "$at/Selancar-$v-arm64.dmg?check"  # 206 1000
   curl -s -o /dev/null -w '%{http_code}\n' "$at/Selancar-0.0.0-arm64.dmg?check"                           # 404
   ```

3. Load it once without `?check`, wait a few minutes, and `scripts/counts.py` has to show one download more.

**If anything is wrong,** delete both routes in the dashboard, or run `wrangler delete` in `counter/`. The files are then served as before, and nothing is counted.

### The Gallery's list

It goes online with 0.1.0, and later whenever `gallery/` changed. No new Selancar is needed for that. Only with the owner's yes.

```sh
python3 scripts/gallery.py --sign ~/.ramu-signing/selancar/gallery-key --out build/gallery    # prints the public key: it has to be the one in Info.plist
cd build/gallery
for f in $(find themes -type f 2>/dev/null) gallery.json gallery.json.sig; do                  # the list comes after the files it names
  wrangler r2 object put "selancar-downloads/gallery/$f" --file "$f" --remote
done
curl -s https://selancar-downloads.akalstack.com/gallery/gallery.json | cmp - gallery.json     # has to say nothing
cd ../..
```

Between the list and its signature an app that asks sees two that do not fit, and stays with what it has. Never upload a list with a lower number, no app would take it. A file of a theme is never changed: a new version has a new name.

### When a release is bad

Put the older `appcast.xml` back, so nobody else gets the bad version. Selancar never goes back to an older version by itself, so people who have it need a new one with a higher number.

## Following Chromium's security releases

This starts with 0.1.0. Chromium's fixes are public the day they come out, so a browser that is late is an easy target.

- **Watch** the "Stable Channel Update for Desktop" posts on [chromereleases.googleblog.com](https://chromereleases.googleblog.com). A new stable version usually comes every week.
- **Within 72 hours** for a fix that is already used in attacks. The post says "an exploit exists in the wild". Leave everything else out of that release.
- **Within a week** for the other security fixes.
- **How:** "Move to a newer Chromium" in [chromium.md](chromium.md), then `scripts/check-engine.sh`, then this checklist.
- **Who:** two people should be able to do it, so that a holiday does not stop it. Until then the owner decides who watches.

## How many people use it

`counter/` stands in front of the disk image and the update list and writes one entry for each: `download`, `update` (Selancar loaded a newer one itself) or `check`, and the version. Cloudflare adds the time. Nothing else is kept: no address, not even a scrambled one, no country, no id and not the whole name of the program that asked. The app sends nothing for this. The version of a check is in the name that Sparkle always sent, `Selancar/0.1.0 Sparkle/2.11.0`, and `make test ONLY=updates` looks that it stays so. A small update, a `.delta`, does not pass the counter and is not counted. The checks show which versions are in use.

Once, by the owner: in Cloudflare's dashboard make an API token with **Account Analytics: Read** and nothing more. Save it in `~/.ramu-signing/selancar/counts-token` with the rights 0600. The number of the account is on the dashboard's first page.

```sh
export SELANCAR_CLOUDFLARE_ACCOUNT=...
scripts/counts.py                             # downloads for each version, checks for each day and version, 30 days
scripts/counts.py --days 90 --json > counts-$(date +%F).jsonl     # to keep: Cloudflare forgets after three months
```

How to read them:

- **Update checks are not people.** One Mac asks up to four times a day, and more often when its owner clicks **Check for Updates**. Some never ask, because that is turned off, the Mac is asleep or somebody built the app from source.
- **For a rough number of Macs in use,** look at the checks of a usual weekday. The number lies between a quarter of them, if all Macs were on all day, and all of them, if each asked once.
- **The part of each version** says more than the total: it shows how quickly an update reaches people.
- **A download is not a person either.** Robots load files too, and one that was begun again counts again. Pieces and going on after a break do not count.
- The days are those of UTC. With very many requests Cloudflare counts a part and multiplies.

Why it is done this way: Cloudflare's own numbers go back about a month, can be estimates and do not know the version that asks. Analytics Engine costs nothing up to 100,000 entries a day, and writing one does not hold up the answer. A database would need an update for every request and could be the thing that breaks a download.

## What changes with Chromium

The release and update parts were built with it in mind. `SELANCAR_CHROMIUM=arm64 scripts/release.sh` packs our build into the app.

| | With WebKit | With Chromium |
| --- | --- | --- |
| App on disk | 29 MB, when it was for both kinds of Mac | 626 MB for Apple silicon |
| Download | 14 MB | 168 MB |
| Making the dmg | seconds | 1 min 20 s |
| Small update, only our own part changed a little | small | 6 KB, made in 4 s |

Both sizes are of 0.1.0, measured on 28 December 2026. The rest was measured on 23 December 2026 on an M4 with an older build. How big the small update to a **new Chromium** is has not been measured.

- **Only for Apple silicon.** Intel may follow. It would then be an app of its own with its own feed address, such as `appcast-x64.xml`, because one app for both would be a download of about 300 MB.
- **Updating works.** An app with Chromium inside was updated by `scripts/try-update.sh` on this Mac, and came back with its tabs.
- **Signing.** `scripts/sign.sh` signs everything nested by itself, helper apps too. The helpers that draw pages and graphics need the right to make machine code while they run. It is in `Resources/Entitlements/`, under the names of the helpers. If they are renamed, for example to "Selancar Helper", rename those files too, or pages will probably stay blank. Tried with the real certificate on 23 December 2026, without sending it to Apple. `scripts/with-signature.sh <command>` runs a command with the certificate in a keychain that exists only while it runs. `SELANCAR_SIGN_TIME=none` leaves out Apple's time stamp, which is only for builds that stay on this Mac.
- **Its own part of the Keychain.** **Always Here** of Sign in for AI lies where only Selancar can read and write. macOS starts an app with that right only when it carries a profile from Apple that fits its certificate. `scripts/sign.sh` takes it from `~/.ramu-signing/selancar/Selancar.provisionprofile` (`SELANCAR_PROFILE` names another place), and `scripts/rights.py` looks whether it fits: the certificate, the app, the date and the part of the Keychain. When something is missing or does not fit, the app is made without the right and starts as before, only without **Always Here**. A real release stops instead. The profile never goes into the repository.
- **Renewing the profile.** It belongs to one certificate. Before that one ends in December 2027, or when there is a new one: sign in to Apple's developer page, open **Certificates, Identifiers & Profiles**, choose **Profiles**, make a new one of the kind **Developer ID** for `com.akalstack.selancar` with the new certificate, and save it in that place with the rights 0600. The team has to stay the same, because the part of the Keychain has its name in it.
- **The Keychain.** Cookies and passwords are locked with a key named "Selancar Safe Storage". macOS gives it only to apps with our signature, so an app that is signed for this Mac only makes macOS ask. Tests use a pretend keychain. `scripts/check-keychain.sh` looks at the real one, and lets a second program try to get into the part that is only for Selancar.
- **Room while updating.** Sparkle unpacks the new app beside the old one. For a moment that takes about 1.4 GB.
- **Memory of older versions.** `generate_appcast` unpacks every older dmg to make small updates. Three older versions, still for both kinds of Mac, needed about 5 GB in the temporary folder.
- **The list of dangerous sites and files.** The key of `SELANCAR_SAFE_BROWSING_KEY` goes into the app's `Info.plist` and only to Google's service for this list. It can be read out of the app, so it is limited at Google to `safebrowsing.googleapis.com`. Looked at on 2026-12-28: Chromium asks only that host, for its lists and for single entries (version 5, and version 4 for some), and both answer with this limit. Google's [terms](https://developers.google.com/safe-browsing/terms) allow **only what is not commercial**, so a paid plan needs Web Risk or an agreement first. They also ask that a warning only suspects, names Google and links to its advisory, and that Settings says that the list has gaps. The app does so. Without a key nothing is asked, nothing is warned of, and Settings says so. With one, Chromium keeps the list on this Mac and sends the first bytes of a scrambled address only when one looks like an entry. Chromium's other reports, which contain whole addresses, are off in our build: those about downloads, about passwords and of its own model for traps.
- **Rights for hardware.** Bluetooth and USB are for signing in with a phone or a security key. macOS asks before the first use of Bluetooth.

### Widevine, once there is a contract

Nothing of this is on today, and nobody has been asked. It waits for the owner, see [what is deferred](DEFERRED.md#stage-4x). The steps as castLabs and Chromium describe them, not tried:

1. The contract and the check by Google's partner, which also says how each build is signed.
2. `enable_widevine = true` in `chromium/args/common.gn`, and a new build. Chromium then fetches Google's module as a component of its own. It is never copied out of Chrome and never put into this repository.
3. Every release is signed by the partner's service, after the framework is in the app and before `scripts/sign.sh`. Any change afterwards makes the signature worthless.
4. Play a protected test video in a normal tab, then offer the sites with protected playback to go back to the normal engine.

## How updates work in the app

- Selancar looks every six hours, and right after starting when the last time is longer ago. The question carries the version and nothing else about the Mac.
- A new version loads in the background and is checked against the key **before** it is unpacked. The feed is signed as well, so nobody on the way can change what it offers.
- One small button shows in the toolbar. The new version takes its place when the person restarts or quits, and all tabs come back even when Selancar normally starts with a new tab.
- An app that was not opened from the Applications folder may not be able to replace itself. Selancar then says to move it there.
- An app built from source has no feed address. It never looks for updates and says so in Settings.
- The code is in `Sources/Selancar/Updates`. [Sparkle](https://sparkle-project.org) does the loading, checking and replacing. The interface is ours.
