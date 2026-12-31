#!/bin/sh
# Takes the pictures of the website from the real app, in light and dark, with made-up sites, a pretend AI and made-up browsers.
#   NUA_APP=build/chromium-arm64/Nua.app scripts/site-pictures.sh [folder, default website/images]
#   ONLY=themes takes only those of the themes, ONLY=task only those of the task, and LOOKS=dark only the dark ones.
# macOS has to allow Screen Recording for the terminal. Needs Pillow for python3, to write WebP.
# With a mouse connected macOS draws wide scroll bars. The pictures never have them.
# Every picture has two pixels for each point, whatever screen is attached: sharp-screen.m makes one that has them.
set -eu
cd "$(dirname "$0")/.."
app="${NUA_APP:-build/chromium-arm64/Nua.app}"
to="${1:-website/images}"
work="$(mktemp -d)"
python3 -B Tools/demo/locked.py 8230 "$work" >/dev/null 2>&1 & sites=$!
PACE=1.2 python3 -B Tools/demo/pretend_ai.py 8227 >/dev/null 2>&1 & ai=$!
clang -fobjc-arc -framework Cocoa scripts/sharp-screen.m -o "$work/sharp-screen"
"$work/sharp-screen" >"$work/screen" & screen=$!
# Asleep it would only give black pictures.
caffeinate -u -t 1
caffeinate -d -w $$ &
# Without a real screen macOS would keep ours as the last one it had, until the display is woken once.
trap 'kill $sites $ai $screen 2>/dev/null; sleep 1; caffeinate -u -t 1; rm -rf "$work"' EXIT
python3 Tools/demo/browsers.py "$work/library" >/dev/null
while [ ! -s "$work/trusted.key" ]; do kill -0 $sites; sleep 0.1; done
while [ ! -s "$work/screen" ]; do kill -0 $screen; sleep 0.1; done

take() {
  "$app/Contents/MacOS/Selancar" --scratch --ai --ai-api http://127.0.0.1:8227/v1 -knowsAIActs YES -AppleShowScrollBars WhenScrolling --browsers "$work/library" \
    --disable-backgrounding-occluded-windows --mute-audio "--ignore-certificate-errors-spki-list=$(cat "$work/trusted.key")" \
    "--host-resolver-rules=MAP *.example 127.0.0.1:8240" --steps "sharp;size:1200,768;look:$look;$1;quit" >"$work/log" 2>&1 ||
    { cat "$work/log"; exit 1; }
}
# The click into the empty part of the sidebar gives the window the colors it has while somebody uses it.
tabs="open:https://boards.example/page/1;open:https://reef.example/page/2;open:https://wind.example/page/3;open:https://journal.example/page/4;open:https://swell.example/page/5"
tidy="wait:1;tab#:1;command:w;tab#:1;run:togglePin;tab#:2;run:togglePin;wait:0.3;group:3,4=Trip to Bali;click:100,640"
for look in ${LOOKS:-light dark}; do
  shot() { echo "shot:$work/$1-$look.png"; }
  if [ "${ONLY:-}" != themes ]; then
  # One task from the question to its Replay.
  take "$tabs;open:https://coastletters.example/;$tidy;tab#:9;wait:2.5;$(shot window);ask:Book a surf lesson for two on Saturday;wait:0.3;button;wait:2;$(shot task-ask);wait:7.1;$(shot task-work);wait:8.5;growPicture;wait:7;$(shot task-card);answer:Buy;wait:6.5;click:500,640;wait:0.5;$(shot task-done);${REPLAY:-replay:3};wait:3;$(shot task-replay)"
  fi
  [ "${ONLY:-}" != task ] || continue
  # The same window in other clothes, so nothing but the look differs.
  themes="$(for theme in deep-sea carbon night-drive orbit summit night-city cherry-blossom; do echo "wear:selancar-$theme;wait:1.5;$(shot "theme-$theme")"; done | tr '\n' ';')"
  take "$tabs;open:https://coastletters.example/;$tidy;command:t;wait:1;$(shot theme-own);${themes%;}"
  [ "${ONLY:-}" != themes ] || continue
  take "$tabs;open:https://tides.example/;open:https://surfschool.example/;$tidy;split:6,7;wait:1.5;$(shot split)"
  take "setup;wait:1.6;enter;wait:0.6;right;wait:0.6;right;wait:0.9;$(shot ai)"
done
python3 - "$work" "$to" <<'END'
import io
import pathlib
import sys

from PIL import Image, ImageCms


def in_srgb(file):
    """macOS saves a picture in the colors of the screen. WebP goes out without its profile, so the colors are changed to
    the ones a browser takes for granted, or all of them come out dull."""
    picture = Image.open(file)
    profile = picture.info.get("icc_profile")
    picture = picture.convert("RGB")
    if not profile:
        return picture
    return ImageCms.profileToProfile(picture, ImageCms.ImageCmsProfile(io.BytesIO(profile)), ImageCms.createProfile("sRGB"))


work, to = map(pathlib.Path, sys.argv[1:])
PHONE = {
    "ask": (848, 8, 1192, 294), "work": (848, 8, 1192, 294), "card": (848, 242, 1192, 642), "done": (848, 215, 1192, 464),
    "replay": (242, 425, 590, 742),
}
LARGE, SMALL = (2400, 1536), (1200, 768)
files = sorted(work.glob("*.png"))
blurred = [file.name for file in files if Image.open(file).size != LARGE]
if blurred or not files:
    sys.exit(f"Not sharp, so nothing was changed: {blurred or 'no pictures'}")
black = [file.name for file in files if max(high for _, high in in_srgb(file).getextrema()) < 100]
if black:
    sys.exit(f"The display was asleep, so nothing was changed: {black}")
for file in files:
    picture = in_srgb(file)
    def save(part, name, quality=82):
        part.save(to / f"{name}.webp", quality=quality, method=6)
    def cut(box):
        return picture.crop([side * 2 for side in box])
    # Of the setup only the left side, so its words stay readable in a small picture.
    if file.stem.startswith("ai-"):
        save(cut((8, 62, 412, 482)), file.stem)
        continue
    # The large one for sharp screens, and one of half the size for phones. index.html names both, with their widths.
    save(picture, f"{file.stem}-2x")
    save(picture.resize(SMALL, Image.LANCZOS), file.stem, 86)
    # A phone gets only what each step is about. index.html has the same sizes.
    if file.stem.startswith("task-"):
        save(cut(PHONE[file.stem.split("-")[1]]), file.stem + "-phone")
    # For the preview of a link. Not every app shows WebP there.
    if file.stem == "window-light":
        picture.resize(SMALL, Image.LANCZOS).save(to / "share.jpg", quality=86)
END
ls -l "$to"
