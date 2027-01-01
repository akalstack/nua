# Release 0.2.0

The first version with the name Nua and the new logo. **It is out since 2027-01-01,** with the owner's yes of that day. What stays under the old name is in [name.md](name.md), and the steps in general are in [releasing.md](releasing.md).

| | |
| --- | --- |
| Commit | `69e10857`, build 885. Later commits only change the website and documents |
| File | `Nua-0.2.0-arm64.dmg`, 175,225,603 bytes |
| SHA-256 | `a1ee47b7cc902ec8424102889443ca72e7f2785baaad23b2f176a1ce59559783` |
| Small updates | from 0.1.2 `Nua885-828.delta`, 15,655,866 bytes. From 0.1.1 `Nua885-822.delta`, 15,625,466 bytes. From 0.1.0 `Nua885-805.delta`, 23,286,174 bytes |
| Chromium | 160.0.8195.88 |

An earlier build, 839 from `130c09d1`, was signed and never published. It lacked two fixes of the engine.

## Checklist

On 2027-01-01 with the published files, if nothing else is said.

- [x] **Tests:** `make test-all` passed on `1246e66b`. After that only the changelog and a document changed. `make check` and `make lint` passed on `69e10857`
- [x] **The newest Chromium.** Google's stable version for the Mac is 160.0.8195.45. Ours is newer
- [x] **No player of its own for H.264, AAC and HEVC.** `scripts/chromium/codecs.sh arm64`: passed
- [x] **Warnings of dangerous sites.** `make test ONLY=engine/dangerous`, with a copy of this app that takes options: passed
- [x] **Apple** accepted the app and the disk image. `spctl` says "Notarized Developer ID" for both, also with the mark of a download, and the app in the image passes the strict check of its signature
- [x] **The app ID, the key for updates, the rights and the parts of the Keychain** are the same as in 0.1.2
- [x] **The small updates** make exactly the app of the disk image out of the real 0.1.2, 0.1.1 and 0.1.0. The signatures of all files and of the list fit the key inside the published 0.1.2
- [x] **The published 0.1.2 updates itself,** once with the whole disk image and once with the small update. See below
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **AirPlay and Google Cast with a real TV.** Not tried
- [ ] **The name and the logo.** No trademark check was made, see [Similar marks](../design/logo/nua/README.md#similar-marks)
- [x] **Publish it.** See below

## The update

Tried in a virtual machine with macOS 27.3, before anything was published. There the unchanged, published 0.1.2 runs with its real app ID and a real Keychain, and nobody's own data is near. It asked a server on this Mac that answered for the address of the downloads, with the files that were published later. The data was made up with the code of 0.1.2.

Afterwards these were there, with the whole image and with the small update: 14 tabs, a pinned tab, a group, 6 bookmarks, 190 entries of the history, 2 chats, a memory, a routine, a skill, the second profile, the extension, the look, the search engine and all cookies, and 3 passwords in Chromium's file. A site that had signed in with a cookie still knew it. Settings showed a saved password in clear, an old passkey signed in again, and both parts of the Keychain with **Always Here** could be read. macOS asked nothing about the Keychain. A site installed as an app opened. The file stays `Selancar.app`, macOS shows Nua, one line says the new name, once, and **Check for Updates** says that this is the newest version. Both ways gave the same app, file by file.

Only with the whole image: the passkey and the password were used by hand, and the installed site was opened. After the small update the same entries were read by a copy that takes options.

**Not shown by this:** the Gatekeeper of the virtual machine is off, so the warning of macOS was only looked at with `spctl` on this Mac. Real data with years of history was not tried.

## Published

Looked at from outside right afterwards: the disk image, the small updates, the update list, the Gallery's list 11 with its signature, and every page and picture of the website are the same as ours, byte for byte. GitHub names the same SHA-256. The tag `v0.2.0` is on `69e10857`. 0.1.2 can still be loaded. selancar.akalstack.com leads to nua.akalstack.com, with path and question.

- **From the public address too,** the published 0.1.2 in the virtual machine loaded the small update, became 0.2.0 and started with its tabs and history
- The counter is version `7dc19e31`. Its deploy turned **Fail open** off on all three routes. It is on again
- The website is version `11d2b48f`, with new pictures. They are sharp now: the page said they were shown smaller than they are. Since 2027-01-01 it is `40d93ee0`, with pictures of their own for phones, taken with four pixels for each point
- The files, and what was online before, are in `/Volumes/Drive/DeveloperData/selancar-release-0.2.0`

To stop it again, see [the way back](name.md#the-way-back).
