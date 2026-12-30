# Release 0.1.0

What was checked for 0.1.0, and what was published. **It is out since 2026-12-30, 12:45 in Jakarta (05:45 UTC),** with the owner's yes of that day. **The counter is online since 13:19 of the same day (06:19 UTC),** with a yes of its own. The steps in general are in [releasing.md](releasing.md).

| | |
| --- | --- |
| Commit | `ef33bd0b`, build 805. Later commits only change documents |
| File | `Selancar-0.1.0-arm64.dmg`, 175,621,137 bytes |
| SHA-256 | `9a54541f0a80980761cc233f1a7470fead9171b87c15e50160ed826e6df636e6` |
| Chromium | 160.0.8195.88 |

## Checklist

- [x] **No player of its own for H.264, AAC and HEVC.** `scripts/chromium/codecs.sh arm64`: only the Mac's own parts
- [x] **The newest Chromium.** On 2026-12-30 Google's list of stable versions for the Mac had 159.0.8154.113 and 160.0.8195.45. Ours is newer. Looked at again right before publishing: the same
- [x] **Warnings of dangerous sites.** The app has the key. `make test ONLY=engine/dangerous` with a build of this commit: 9 checks passed, Google's test pages are stopped
- [x] **`make test-all FORCE=1`:** everything passed. 904 rules, 567 of the core, 700 window, 79 movement and 278 AI tests
- [x] **`make test ONLY=updates`:** passed
- [x] **The whole engine check:** 22 of 23 groups passed in one run, and the last one except for calls with a microphone. macOS had a permission question open behind the locked screen, and until somebody answered it no browser that a script started got a microphone, Google Chrome neither. After the owner answered, on the same day and with the same code, `make test ONLY=engine/calls` passed with all 34 checks
- [x] **CHANGELOG** names 0.1.0. Its part is the text of the release
- [x] **`docs/DEFERRED.md`** and "What does not work yet" on the website are true
- [x] **`website/privacy.html`** names every connection, AirPlay too, and says what `counter/` counts
- [x] **`scripts/release.sh`** ended without an error. Apple accepted the app and the disk image. `spctl` says "Notarized Developer ID" for both, and the app in the image passes the strict check of its signature. It takes no options of the program that starts it
- [x] **The Gallery's list** is signed: 80 entries, list 9, with the key that is in `Info.plist`
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **The version before updates to it.** There is none. The update test does it with made-up versions
- [x] **A Mac with Apple silicon starts it.** The same code ran in all of the checks above, on an M4
- [x] **Publish it.** On 2026-12-30, without the counter. See below

## Published

| What | Where | Compared with ours |
| --- | --- | --- |
| Website and privacy page | https://selancar.akalstack.com, version `fc4b65c9` | The same |
| Disk image | https://selancar-downloads.akalstack.com/Selancar-0.1.0-arm64.dmg | The same, byte for byte |
| List of updates | https://selancar-downloads.akalstack.com/appcast.xml | The same |
| The Gallery's list | https://selancar-downloads.akalstack.com/gallery/gallery.json and `.sig` | The same |
| Tag | `v0.1.0` on `ef33bd0b` | |
| Release, marked as a pre-release | https://github.com/akalstack/selancar/releases/tag/v0.1.0 | GitHub names the same SHA-256 |

The notes on GitHub have one line more than the CHANGELOG of that commit: AirPlay has not been tried with a real TV.

**Looked at from outside afterwards,** without signing in anywhere:

- The button of the website leads to the disk image. The file has the SHA-256 above, from our address and from GitHub
- With the mark of a download on it, `spctl` accepts the disk image and the app in it: "Notarized Developer ID". Apple's ticket is attached to both, and the strict check of the signature passes
- The signatures of the update list, of the disk image in it and of the Gallery's list are valid with the keys in the app
- The app from that download took https://example.com as Markdown with `--command`

**Not seen:** the window of exactly this download. A start with `--scratch --background` ended by itself after seconds, as it should when nothing is to do in the background. The same code opened windows in all checks before. macOS's question at the first start of a download was not seen either, that is part of trying it on another Mac.

## The counter

Online since 2026-12-30, 13:19 in Jakarta (06:19 UTC), version `f94771da`, with the owner's yes of that day. Both routes have **Fail open**. Looked at from outside right after the deploy, and again after Fail open:

- The update list, the Gallery's list and its signature are the same as before, byte for byte. All three signatures are valid
- The whole disk image has the SHA-256 above. A piece of it, a download that went on after a break, and a file that does not exist are answered as before
- One download and one update check without `?check` were in the numbers within two minutes. Each entry has its kind, the version and the time, and nothing else. The checks with `?check` were not counted
- That one download and that one check are ours. What was loaded before 13:19 was not counted

**Not tried:** more than 100,000 requests in a day, which is when Fail open matters.

The numbers: `scripts/counts.py`, after the owner made the token, see [releasing.md](releasing.md#how-many-people-use-it).

**Turn it off:** `(cd counter && wrangler delete)`, or delete both routes of `selancar-counter` in Cloudflare's dashboard. Downloads and updates go on without it. The website's sentences about counting then have to go.

## Take it back

Whoever has loaded it keeps it. Selancar never goes back by itself, so a mistake is best mended with a new version. To stop new downloads, in this order:

```sh
# 1. The website as it was before the download link, still with the new privacy page.
(cd website && wrangler rollback 586436f5-9750-442e-b72e-e2de7a70fa0b)
# 2. The list of updates first, then the file it names.
wrangler r2 object delete selancar-downloads/appcast.xml --remote
wrangler r2 object delete selancar-downloads/Selancar-0.1.0-arm64.dmg --remote
# 3. GitHub: hide the release and keep the tag.
gh release edit v0.1.0 --draft
```

The files stay in `/Volumes/Drive/DeveloperData/selancar-release-0.1.0` on the owner's drive. The next release needs the disk image.
