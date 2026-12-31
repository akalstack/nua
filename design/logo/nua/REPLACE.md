# From the S to the n

Every place in the repository that uses the old logo, and what takes its place. Old paths begin in `design/logo/final/`, new ones in `design/logo/nua/`. Line numbers are those of commit 1214a9e6. Nothing of this is done yet.

## Files that are copied

| Place | Old | New |
| --- | --- | --- |
| `scripts/build.sh:53` | `Assets.car`, `Selancar.icns` | `Assets.car`, `Nua.icns` |
| `scripts/build.sh:55` | `icon-1024.png` | `icon-1024.png` |
| `Resources/Info.plist:8-9` | `CFBundleIconFile` and `CFBundleIconName` are `Selancar` | Both `Nua`. The name is inside `Assets.car`, so the old one finds no icon |
| `scripts/dmg/settings.py:10` | `Contents/Resources/Selancar.icns` | `Contents/Resources/Nua.icns` |
| `website/images/favicon.svg` | copy of `small/favicon.svg` | `small/favicon.svg` |
| `website/images/logo.svg` | the mark with its motion, as `../animation/selancar-settle.svg` | `animation/nua-settle.svg` |

`website/index.html:23,30`, `privacy.html:23,29` and `404.html:13,19` show those two website files by name, so they need no new path.

## Shapes drawn in code

These draw the S themselves, and a new file changes nothing there. **Everywhere the upper drop is the lower one turned by 180 degrees. The arch is not the turned stem, so each part needs its own path, and the turning goes.**

| Place | What it draws | New shape |
| --- | --- | --- |
| `Sources/Selancar/Brand/LogoView.swift:178` `drop` | Mark from 24 points | `mark/mark-color.svg`, `stem` and `arch`, also on 96 |
| `LogoView.swift:182` `smallDrop` | Mark below 24 points | `small/mark-16.svg` times 6 |
| `LogoView.swift:35-41` | Gradients, and the turned upper drop | Stem (19, 94) to (19, 8), arch (83, 76) to (36, 8), locations 0.1 and 1 |
| `LogoView.swift:148` `settle()` | Motion on the first page of setup | `animation/nua-settle.svg` |
| `LogoView.swift:214` `RaisedDrop` | Side, light and shadow of the large logo | The same for stem and arch. The gradient of the side goes the new way too |
| `Sources/Selancar/App/StatusIcon.swift:113-129` | Menu bar | `small/MenuBarTemplate.svg`. Look at the small sign in the corner: it now cuts into the foot of the arch |
| `Sources/Selancar/Look/AppIcon.swift:98` | Reads `icon-1024.png` in tests | `design/logo/nua/icon-1024.png` |
| `AppIcon.swift:126-157` `draw` | Dock icon in the colors of a theme | `mark/mark-color.svg` with the gradients above |

**`AppIcon.swift` needs `icon-1024.png` and the new shapes in the same commit.** It takes the light from the picture by comparing it with its own drawing, so an S on one side and an n on the other gives a broken icon.

These use `LogoView` and follow by themselves: `SetupView.swift:63`, `WindowPicture.swift:157`, `StartView.swift:30`, `TranscriptView.swift:172`.

The color values stay the same. Where the code says tail and head, the tail is now the foot and the head the top: `lower` is the stem, `upper` is the arch. This is in `Theme.swift:71-76`, `Palette.swift:62,119-124`, `PaletteMaker.swift:94` and `IconColors.swift`. Keep the order in which `IconColors` is saved, or chosen icons lose their colors.

## Pictures that show the S

They come from the real app, so take them again with `scripts/site-pictures.sh` once the app draws the n:

- `website/images/ai-*.webp` (setup)
- `website/images/theme-*.webp` (new tab)
- `website/images/task-done-*.webp`, also for phones, and `task-replay-light.webp` and `task-replay-dark.webp` (chat)

The other pictures show no logo.

## Words

- `design/logo/README.md` describes the S. `design/logo/nua/README.md` takes its place.
- `docs/PLAN.md:1523,1751,1867,1889` describe the two drops and the S.
- Comments that name old files: `LogoView.swift:4,147,177,181`, `StatusIcon.swift:112,120`, `AppIcon.swift:94,125`, `Theme.swift:71`, `IconColors.swift:4,16`.

## Nothing to do

- `scripts/dmg/picture.swift` draws the background of the disk image. It takes only the blue of the logo, which stays.
- `mark/`, `wordmark/`, `lockup/`, `icon-layers/`, `looks/`, `icon-light.svg`, `icon-dark.svg` and the PNGs in `small/` are used by nothing in the repository. They are for documents and other places.
