#!/bin/sh
# Takes the pictures of the website from the real app, in light and dark, with made-up sites, a pretend AI and made-up browsers.
#   SELANCAR_APP=build/chromium-arm64/Selancar.app scripts/site-pictures.sh [folder, default website/images]
#   ONLY=themes takes only those of the themes.
# macOS has to allow Screen Recording for the terminal, and the screen has to be on. Needs Pillow for python3, to write WebP.
set -eu
cd "$(dirname "$0")/.."
app="${SELANCAR_APP:-build/chromium-arm64/Selancar.app}"
to="${1:-website/images}"
work="$(mktemp -d)"
python3 -B Tools/demo/locked.py 8230 "$work" >/dev/null 2>&1 & sites=$!
PACE=1.2 python3 -B Tools/demo/pretend_ai.py 8227 >/dev/null 2>&1 & ai=$!
trap 'kill $sites $ai 2>/dev/null; rm -rf "$work"' EXIT
python3 Tools/demo/browsers.py "$work/library" >/dev/null
while [ ! -s "$work/trusted.key" ]; do kill -0 $sites; sleep 0.1; done

take() {
  "$app/Contents/MacOS/Selancar" --scratch --ai --ai-api http://127.0.0.1:8227/v1 -knowsAIActs YES --browsers "$work/library" \
    --disable-backgrounding-occluded-windows --mute-audio "--ignore-certificate-errors-spki-list=$(cat "$work/trusted.key")" \
    "--host-resolver-rules=MAP *.example 127.0.0.1:8240" --steps "size:1200,768;look:$look;$1;quit" >"$work/log" 2>&1 ||
    { cat "$work/log"; exit 1; }
}
# The click into the empty part of the sidebar gives the window the colors it has while somebody uses it.
tabs="open:https://boards.example/page/1;open:https://reef.example/page/2;open:https://wind.example/page/3;open:https://journal.example/page/4;open:https://swell.example/page/5"
tidy="tab#:1;command:w;app:1,2;group:3,4=Trip to Bali;click:100,640"
for look in ${LOOKS:-light dark}; do
  shot() { echo "shot:$work/$1-$look.png"; }
  if [ "${ONLY:-}" != themes ]; then
  # One task from the question to its Replay.
  take "$tabs;open:https://coastletters.example/;$tidy;tab#:9;wait:2.5;$(shot window);ask:Book a surf lesson for two on Saturday;wait:0.3;button;wait:1;$(shot task-ask);wait:7.6;$(shot task-work);wait:9;growPicture;wait:7;$(shot task-card);answer:Buy;wait:7;$(shot task-done);${REPLAY:-replay:3};wait:3;$(shot task-replay)"
  fi
  # The same window in other clothes, so nothing but the look differs.
  themes="$(for theme in deep-sea carbon night-drive orbit summit night-city cherry-blossom; do echo "wear:selancar-$theme;wait:1.5;$(shot "theme-$theme")"; done | tr '\n' ';')"
  take "$tabs;open:https://coastletters.example/;$tidy;command:t;wait:1;$(shot theme-own);${themes%;}"
  [ "${ONLY:-}" != themes ] || continue
  take "$tabs;open:https://tides.example/;open:https://surfschool.example/;$tidy;split:6,7;wait:1.5;$(shot split)"
  take "setup;wait:1.6;enter;wait:0.6;right;wait:0.6;right;wait:0.9;$(shot ai)"
done
python3 - "$work" "$to" <<'END'
import pathlib
import sys

from PIL import Image

work, to = map(pathlib.Path, sys.argv[1:])
PHONE = {
    "ask": (848, 8, 1192, 222), "work": (848, 300, 1192, 650), "card": (848, 165, 1178, 600), "done": (848, 165, 1178, 425),
    "replay": (242, 425, 590, 742),
}
for file in sorted(work.glob("*.png")):
    picture = Image.open(file).convert("RGB")
    scale = picture.width // 1200  # 2 on a Retina screen, which gives sharper pictures.
    def save(box, name):
        part = picture.crop([side * scale for side in box]) if box else picture
        part.save(to / f"{name}.webp", quality=86, method=6)
    # Of the setup only the left side, so its words stay readable in a small picture.
    save((8, 62, 412, 482) if file.stem.startswith("ai-") else None, file.stem)
    # A phone gets only what each step is about, at the size it has in the app. index.html has the same sizes.
    step = file.stem.split("-")[1]
    if file.stem.startswith("task-"):
        save(PHONE[step], file.stem + "-phone")
    # For the preview of a link. Not every app shows WebP there.
    if file.stem == "window-light":
        picture.resize((1200, 768)).save(to / "share.jpg", quality=86)
END
ls -l "$to"
