# Release 0.1.0

What was checked before 0.1.0 can be published, on 2026-12-30. **Nothing is online yet:** no file, no tag, no release, no counter and no new text of the website. The steps in general are in [releasing.md](releasing.md).

| | |
| --- | --- |
| Commit | `ef33bd0b`, build 805. Later commits only change documents |
| File | `Selancar-0.1.0-arm64.dmg`, 175,621,137 bytes |
| SHA-256 | `9a54541f0a80980761cc233f1a7470fead9171b87c15e50160ed826e6df636e6` |
| Chromium | 160.0.8195.88 |

## Checklist

- [x] **No player of its own for H.264, AAC and HEVC.** `scripts/chromium/codecs.sh arm64`: only the Mac's own parts
- [x] **The newest Chromium.** On 2026-12-30 Google's list of stable versions for the Mac had 159.0.8154.113 and 160.0.8195.45. Ours is newer. Look again on the day of publishing
- [x] **Warnings of dangerous sites.** The app has the key. `make test ONLY=engine/dangerous` with a build of this commit: 9 checks passed, Google's test pages are stopped
- [x] **`make test-all FORCE=1`:** everything passed. 904 rules, 567 of the core, 700 window, 79 movement and 278 AI tests
- [x] **`make test ONLY=updates`:** passed
- [ ] **The whole engine check:** 22 of 23 groups passed, and the last one except for **calls with a microphone**. On that day macOS's sound service on this Mac did not answer when a browser opened a microphone. Google Chrome 159 stopped in the same place, so it says nothing about Selancar. Camera alone, screen sharing and all questions of sites work. The owner left it for later on 2026-12-30. Seen afterwards: the screen was locked, with seven permission questions of macOS open behind it. One of them can be what the sound service waits for, so answer them first. To be run again when the Mac's sound works, after `make build && scripts/chromium/bundle.sh arm64`: `make test ONLY=engine/calls`
- [x] **CHANGELOG** names 0.1.0. Its part is the text of the release
- [x] **`docs/DEFERRED.md`** and "What does not work yet" on the website are true
- [x] **`website/privacy.html`** names every connection, AirPlay too, and says what `counter/` counts
- [x] **`scripts/release.sh`** ended without an error. Apple accepted the app and the disk image. `spctl` says "Notarized Developer ID" for both, and the app in the image passes the strict check of its signature. It takes no options of the program that starts it
- [x] **The Gallery's list** is signed: 80 entries, list 9, with the key that is in `Info.plist`
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **The version before updates to it.** There is none. The update test does it with made-up versions
- [x] **A Mac with Apple silicon starts it.** The same code ran in all of the checks above, on an M4
- [ ] **Publish it.** Only with the owner's yes

## Publish

In this order, so that nothing names a file that is not there yet, and nothing is counted before the privacy page says so. From the folder of the repository:

```sh
# 0. The build folder was emptied by something else twice on 2026-12-30. The same files are kept outside of the checkout.
kept=/Volumes/Drive/DeveloperData/selancar-release-0.1.0
[ -d build/release ] || { mkdir -p build/release && cp "$kept"/SHA256SUMS "$kept"/*.dmg "$kept"/appcast.xml "$kept"/notes.md build/release/; }
[ -d build/gallery ] || cp -R "$kept/gallery" build/gallery

# 1. The website with its new privacy page. It still says that 0.1.0 is not out.
(cd website && WRANGLER_SEND_METRICS=false wrangler deploy)

# 2. The files, and the feed last.
cd build/release
shasum -a 256 -c SHA256SUMS
wrangler r2 object put selancar-downloads/Selancar-0.1.0-arm64.dmg --file Selancar-0.1.0-arm64.dmg --content-type application/x-apple-diskimage --remote
curl -s "https://selancar-downloads.akalstack.com/Selancar-0.1.0-arm64.dmg?check" | cmp - Selancar-0.1.0-arm64.dmg    # has to say nothing
wrangler r2 object put selancar-downloads/appcast.xml --file appcast.xml --content-type application/xml --remote
cd ../..

# 3. The Gallery's list.
cd build/gallery
for f in gallery.json gallery.json.sig; do wrangler r2 object put "selancar-downloads/gallery/$f" --file "$f" --remote; done
curl -s https://selancar-downloads.akalstack.com/gallery/gallery.json | cmp - gallery.json    # has to say nothing
cd ../..

# 4. The counter. It needs its own yes. Then "Fail open" and the checks in releasing.md, "The counter".
(cd counter && WRANGLER_SEND_METRICS=false wrangler deploy)

# 5. The tag and the release on GitHub.
git tag -a v0.1.0 -m "Selancar 0.1.0" ef33bd0b
git push origin v0.1.0
gh release create v0.1.0 build/release/Selancar-0.1.0-arm64.dmg --prerelease --title "Selancar 0.1.0" --notes-file build/release/notes.md

# 6. The link on the website, see website/README.md, "The download". Then deploy it once more as in 1.
```
