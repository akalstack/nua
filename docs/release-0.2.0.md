# Release 0.2.0

The first version with the name Nua and the new logo. **It is not published.** Signed and notarized on 2026-12-31. What stays under the old name is in [name.md](name.md).

**Build it again before publishing.** The signed file below is from `130c09d1` and lacks two fixes made since. It crashes on "Back to safety" on a warning with no page before it, and wherever else Chromium's own new tab page comes up in a tab of Nua. And "Relaunch" on a page of Chromium closes the app instead of starting it again. Both fixes are in the engine, so Chromium is built again too. Then sign, notarize and check again.

| | |
| --- | --- |
| Commit | `130c09d1`, build 839. When the app changes before it is published, build it again and repeat the checks |
| File | `Nua-0.2.0-arm64.dmg`, 175,422,117 bytes |
| SHA-256 | `61eed1e5168821acae01a2c070d7060e5b7e6ae7f557dea46c88bdecfc8d31b3` |
| Small updates | from 0.1.2 `Nua839-828.delta`, 6,370,498 bytes. From 0.1.1 `Nua839-822.delta`, from 0.1.0 `Nua839-805.delta` |
| Where | `/Volumes/Drive/DeveloperData/selancar-release-0.2.0`, nothing uploaded |

## Checklist

- [x] **Tests:** 924 rules, 567 of the core, 730 window, 79 movement and 280 AI tests passed
- [x] **The engine check:** passed. Before, three checks were wrong and not the app: two still expected the old name, and the one for the developer tools ended early when another part had left an empty tab
- [x] **Google Cast** with a test receiver, and **warnings of dangerous sites**: passed
- [x] **The published 0.1.2 updates to exactly this app,** also with the small update alone. The file stays `Selancar.app`, macOS shows Nua, and tabs, groups, pins, bookmarks, history, memory, themes, routines, profiles, settings and both commands are there. One line says the new name, once. Copies with the name, the key and the address of the test
- [x] **Apple** accepted the app and the disk image. `spctl` says "Notarized Developer ID"
- [x] **Cookies** that 0.1.2 locked with the key of the Keychain are read by 0.2.0
- [ ] **Always Here and passkeys after the update.** macOS gives nobody these parts of the Keychain while the screen is locked, and it was. Both versions have the same rights to them. Run `scripts/check-keychain.sh` with `OLD_APP` while the Mac is unlocked
- [ ] **The newest Chromium.** Look again on the day it is published
- [ ] **On another Mac,** downloaded with a browser. Only the owner can do that
- [ ] **The name and the logo.** No trademark check was made, see [Similar marks](../design/logo/nua/README.md#similar-marks)
- [ ] **New pictures for the website,** with the new name and logo: `scripts/site-pictures.sh`
- [ ] **Publish it,** in the order of [name.md](name.md#publish-020), with the owner's yes
