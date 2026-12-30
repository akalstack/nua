# Release 0.1.1

What was checked for 0.1.1, and what was published. **It is out since 2026-12-30, about 17:36 in Jakarta (10:36 UTC),** with the owner's yes of that day. The steps in general are in [releasing.md](releasing.md).

| | |
| --- | --- |
| Commit | `7606782b`, build 822. Later commits only change documents |
| File | `Selancar-0.1.1-arm64.dmg`, 175,695,613 bytes |
| SHA-256 | `c8bfbb27a4239c5222952214648c2f807ad9eea45ba8eb48358baa8f4eda25b0` |
| Small update from 0.1.0 | `Selancar822-805.delta`, 17,821,666 bytes |
| Chromium | 160.0.8195.88 |

## Checklist

The app was tested on `d4a83f4d`. The only change after that is one line in the script of the update test, which was run again.

- [x] **No player of its own for H.264, AAC and HEVC.** `scripts/chromium/codecs.sh arm64`: only the Mac's own parts
- [x] **The newest Chromium.** On 2026-12-30 Google's list of stable versions for the Mac had 160.0.8195.45 as its newest. Ours is newer
- [x] **Warnings of dangerous sites.** `make test ONLY=engine/dangerous`: passed
- [x] **`make test-all FORCE=1`:** everything passed. 921 rules, 567 of the core, 728 window, 79 movement and 279 AI tests
- [x] **The whole engine check:** passed. In the runs before, the first page or a test extension once took longer to start than the 8 seconds allowed. macOS's log of one of them shows a very slow start of the engine, most likely read from the drive again on a Mac short of memory. These two may now take 40 seconds
- [x] **Google Cast,** `make test ONLY=engine/cast`: passed, with a test receiver on this Mac
- [x] **`make try-update`:** passed. The run before counted a request for `/` that no update makes, so the test counts only files of an update now
- [x] **CHANGELOG** names 0.1.1. Its part is the text of the release
- [x] **`docs/DEFERRED.md`** and "What does not work yet" on the website are true
- [x] **`website/privacy.html`** names every connection, with AirPlay for YouTube and Google Cast
- [x] **`scripts/release.sh`** ended without an error. Apple accepted the app and the disk image. `spctl` says "Notarized Developer ID" for both, and the app in the image passes the strict check of its signature. It takes no options of the program that starts it
- [x] **The Gallery** did not change since 0.1.0
- [x] **The version before updates to it.** The app of the published 0.1.0 became the app of this disk image by itself, with both tabs back, also when the person only quits, and with the small update alone. Copies with the name, the key and the address of the test
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **AirPlay and Google Cast with a real TV.** Not tried
- [x] **Publish it.** On 2026-12-30. See below

## Published

Looked at from outside right afterwards: the disk image, the small update and the update list are the same as ours, byte for byte, and GitHub names the same SHA-256. The website is version `b2c4b4f7`, and both of its pages are the same as in the repository. The tag `v0.1.1` is on `7606782b`.

These were the steps. The website goes before the list of updates, so its privacy page is right before anybody gets the new version.

```sh
v=0.1.1; d=/Volumes/Drive/DeveloperData/selancar-release-$v
wrangler r2 object put selancar-downloads/Selancar-$v-arm64.dmg --file $d/Selancar-$v-arm64.dmg --content-type application/x-apple-diskimage --remote
wrangler r2 object put selancar-downloads/Selancar822-805.delta --file $d/Selancar822-805.delta --content-type application/octet-stream --remote
curl -sI "https://selancar-downloads.akalstack.com/Selancar-$v-arm64.dmg?check" | head -1       # both have to say 200
curl -sI "https://selancar-downloads.akalstack.com/Selancar822-805.delta?check" | head -1
(cd website && WRANGLER_SEND_METRICS=false wrangler deploy)
wrangler r2 object put selancar-downloads/appcast.xml --file $d/appcast.xml --content-type application/xml --remote

git tag -a v$v -m "Selancar $v" 7606782b
git push origin v$v
gh release create v$v $d/Selancar-$v-arm64.dmg --prerelease --title "Selancar $v" --notes-file $d/notes.md
```

To stop it again: put the `appcast.xml` of `/Volumes/Drive/DeveloperData/selancar-release-0.1.0` back, then `wrangler rollback` in `website/`. Whoever has 0.1.1 keeps it.
