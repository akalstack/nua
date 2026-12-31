# From Selancar to Nua

The owner chose the name Nua on 2026-12-31. It is Irish for "new", and said "NOO-ah". The app has it from version 0.2.0 on, which is not released yet. The website and the code have it since 2026-12-31. The repository on GitHub and the address of the downloads keep the old name for now.

## Why the inner name stays

**Inside, everything is still called selancar:** modules, folders, namespaces, patches, settings of the build and the program file. There are about 7,600 places. Nobody who uses the app sees them, and changing them would only add risk. New code follows its neighbours.

Some of them must never change, because people would lose something:

| Stays | Why |
| --- | --- |
| App ID `com.akalstack.selancar` and those under it | Permissions of macOS, the default browser, updates, sites installed as apps |
| Keychain names: "Selancar Safe Storage", `com.akalstack.selancar.*`, the access groups | Cookies, passwords, passkeys, keys of AI services, Always Here |
| Data folder `~/Library/Application Support/Selancar`, and the settings of the app ID | Tabs, history, chats, everything else |
| Folder `~/Applications/Selancar Apps.localized` | Sites installed as apps. Finder shows it as "Nua Apps" |
| The update key, the feed `selancar-downloads.akalstack.com/appcast.xml`, the Gallery's address and key | Every installed version asks there |
| `.selancartheme`, `.selancaraction`, `selancar-…` in skills, `selancar:` addresses, `selancarMacro` | Files that people have |
| "Selancar" as the maker in the Gallery's list and in themes | 0.1.x would take ours for one of somebody else. The app shows it as Nua, see `OurName.swift` |
| `https://selancar.akalstack.com/a2ui/v1/catalog.json` | The name of the parts for cards, which AI programs know. It is never loaded by the app |
| `selancar-mcp`, and the entry `selancar` in other AI apps | It is written in their settings. New entries are called `nua` |

## The file of the app

- **The disk image has `Nua.app`.** Who is new gets this.
- **An update keeps the file name it finds, `Selancar.app`.** Sparkle puts the new version in the place of the old one. That is on purpose: the Dock, the command for the terminal and other AI apps lead to this path.
- **macOS shows it as Nua all the same,** in the Finder, the Dock and its questions. For that, `CFBundleDisplayName` in Info.plist is the old file name, and the name in `InfoPlist.strings` is the new one. A Terminal still shows the real file name.
- **Never two.** Opened from the disk image, Nua takes the place of a `Selancar.app` in Applications. Dragged beside it by hand, it offers once to keep only the new one.

## Where the old name can still be seen

- The file name in a Terminal, for who updated, and the program file in both
- "Selancar Safe Storage" and the other entries in Keychain Access, and in a question of macOS about them
- The entry in the settings of AI apps that were connected before 0.2.0
- `selancar-downloads.akalstack.com`, under a download and on the privacy page, and `akalstack/selancar` on GitHub
- Endings of files, and `selancar:` in the address of Settings
- The one line after the update, the changelog of older versions, and the notes of earlier stages in this folder

## The website

It is at nua.akalstack.com, a Worker named `nua` from `website/`. The Worker `selancar` from `website-old/` leads every page of selancar.akalstack.com there, with its path and what comes after `?`.

- **The app loads nothing from selancar.akalstack.com.** Versions 0.1.x name it in links and in a header that says who asks. The list for protected video comes from GitHub, updates and the Gallery from selancar-downloads.akalstack.com. So nothing needs an exception.
- The page gives version 0.1.2 and says that it still has the old name, until 0.2.0 is out.

## Publish 0.2.0

Only with the owner's yes, in this order. The commands of a release are in [releasing.md](releasing.md#publish).

1. **Counter:** `cd counter && wrangler deploy`, for the files called `Nua-…`. Look that **Fail open** is on for all three routes, and check it as [releasing.md](releasing.md#the-counter) says.
2. **The release:** the disk image, the small updates, and `appcast.xml` last. Then the tag and the release on GitHub.
3. **The website:** version and address of the download, and without the line about the old name in 0.1.2, see [its README](../website/README.md#the-download).
4. **The Gallery's list,** number 11, whose notes say Nua.

On their own, whenever the owner wants:

- **The repository:** rename it on GitHub to `akalstack/nua` (Settings > General). Old links, clones and the list for protected video go on working, as long as nobody makes a new `akalstack/selancar`. Then change our links in `README.md`, `CONTRIBUTING.md`, `.github/`, `website/`, `GalleryApps.swift` and `PlaybackLists.swift`, and in each checkout `git remote set-url origin git@github.com:akalstack/nua.git`.
- **akalstack.com** names Selancar in `README.md`, `scripts/og.html`, `src/components/apps.tsx`, `src/components/hero.tsx`, `src/pages/index.astro`, `privacy.astro`, `terms.astro` and `public/apps/selancar.svg`. It is another repository and gets its own change. So do profiles and posts elsewhere.

## The way back

- **The old address:** `wrangler rollback f4c1a307-77f4-49b7-8c38-3d1c48e64617 --name selancar` brings the old website back there (its version of 2026-12-30). The new one can stay or be deleted with `wrangler delete --name nua`. Browsers remember the redirect for an hour.
- **The counter:** `wrangler rollback --name selancar-counter`.
- **The Gallery:** a list with a higher number and the old words. Apps take no lower number.
- **The repository:** rename it back. GitHub then leads the other way.
- **The update, for people who do not have it yet:** put the `appcast.xml` of 0.1.2 back.
- **For who has it already:** the app never goes back by itself. By hand: quit Nua, put it in the Trash, load [0.1.2](https://selancar-downloads.akalstack.com/Selancar-0.1.2-arm64.dmg), and turn off automatic updates in it, or it gets 0.2.0 again.
