# Release 0.1.2

What was checked for 0.1.2, and what was published. **It is out since 2026-12-30,** with the owner's yes of that day. The steps in general are in [releasing.md](releasing.md).

It takes one entry out of the menu of a picture: with VoiceOver on, Chromium offers descriptions from Google there, and Selancar leaves out what belongs to Google. The app is otherwise 0.1.1.

| | |
| --- | --- |
| Commit | `43666291`, build 828. Later commits only change documents |
| File | `Selancar-0.1.2-arm64.dmg`, 175,690,175 bytes |
| SHA-256 | `6ff0888d5f6f5a9a7bf95a7ff9393c3844cc629aa3e0554ab4eea2e5bf1701aa` |
| Small updates | from 0.1.1 `Selancar828-822.delta`, 1,776,062 bytes. From 0.1.0 `Selancar828-805.delta`, 17,815,846 bytes |
| Chromium | 160.0.8195.88 |

## Checklist

All of it on 2026-12-30, on exactly this commit.

- [x] **No player of its own for H.264, AAC and HEVC.** `scripts/chromium/codecs.sh arm64`: only the Mac's own parts
- [x] **The newest Chromium.** Google's list of stable versions for the Mac has 160.0.8195.45 as its newest. Ours is newer
- [x] **Warnings of dangerous sites.** `make test ONLY=engine/dangerous`: passed
- [x] **`make test-all FORCE=1`:** everything passed. 921 rules, 567 of the core, 728 window, 79 movement and 279 AI tests
- [x] **The whole engine check:** passed. It now looks at the menu of a picture as if VoiceOver were on
- [x] **Google Cast,** `make test ONLY=engine/cast`: passed, with a test receiver on this Mac
- [x] **`make try-update`:** passed
- [x] **CHANGELOG** names 0.1.2. Its part is the text of the release
- [x] **`docs/DEFERRED.md`** and "What does not work yet" on the website are still true
- [x] **`website/privacy.html`** names every connection. This version adds none
- [x] **`scripts/release.sh`** ended without an error. Apple accepted the app and the disk image. `spctl` says "Notarized Developer ID" for both, and the app in the image passes the strict check of its signature
- [x] **The Gallery** suggests Deep Sea, Carbon and Summit now. Its list 10 is signed and online
- [x] **The version before updates to it.** The app of the published 0.1.1 became the app of this disk image, also with the small update alone. Copies with the name, the key and the address of the test
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **AirPlay and Google Cast with a real TV.** Not tried
- [x] **Publish it.** On 2026-12-30. See below

The runs before this one failed. Apart from the entry of Google the mistakes were in the tests and not in the app. Tests took over settings from the one before, made up chats before the AI core had read its own, gave a sign-in one second, or counted a window that was just closing. The core tests now leave room for the window tests beside them.

## Published

Looked at from outside right afterwards: the disk image, both small updates, the update list, the Gallery's list with its signature and both pages of the website are the same as ours, byte for byte, and GitHub names the same SHA-256. The website is version `f4c1a307`. The tag `v0.1.2` is on `43666291`.

These were the steps. The files are in `/Volumes/Drive/DeveloperData/selancar-release-0.1.2`.

```sh
v=0.1.2; d=/Volumes/Drive/DeveloperData/selancar-release-$v
wrangler r2 object put selancar-downloads/Selancar-$v-arm64.dmg --file $d/Selancar-$v-arm64.dmg --content-type application/x-apple-diskimage --remote
for f in Selancar828-822.delta Selancar828-805.delta; do
  wrangler r2 object put selancar-downloads/$f --file $d/$f --content-type application/octet-stream --remote
done
for f in Selancar-$v-arm64.dmg Selancar828-822.delta Selancar828-805.delta; do
  curl -sI "https://selancar-downloads.akalstack.com/$f?check" | head -1                        # each has to say 200
done

sed -i '' 's/0\.1\.1/0.1.2/g' website/index.html website/privacy.html website/README.md         # and the link in README.md, if it names a version
git commit -am "The website gives 0.1.2" && git push origin HEAD:main
(cd website && WRANGLER_SEND_METRICS=false wrangler deploy)
wrangler r2 object put selancar-downloads/appcast.xml --file $d/appcast.xml --content-type application/xml --remote

git tag -a v$v -m "Selancar $v" 43666291
git push origin v$v
gh release create v$v $d/Selancar-$v-arm64.dmg --prerelease --title "Selancar $v" --notes-file $d/notes.md
```

To stop it again: put the `appcast.xml` of `/Volumes/Drive/DeveloperData/selancar-release-0.1.1` back, then `wrangler rollback` in `website/`. Whoever has 0.1.2 keeps it.
