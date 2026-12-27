#!/usr/bin/env python3
"""The licenses of the AI core's crates, for the app. All of them ask to be passed on with it.

  scripts/licenses.py           writes Resources/AI-core-LICENSES.txt again, after a crate came, went or changed
  scripts/licenses.py --check   says whether that file has the crates of core/Cargo.lock

What is only used to build or to test is not in the app, and so not in the list."""
import hashlib, json, pathlib, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCK, LIST = ROOT / "core/Cargo.lock", ROOT / "Resources/AI-core-LICENSES.txt"
stamp = f"Made by scripts/licenses.py from core/Cargo.lock {hashlib.sha256(LOCK.read_bytes()).hexdigest()[:16]}"

if "--check" in sys.argv:
    if not LIST.exists() or stamp not in LIST.read_text():
        sys.exit("Resources/AI-core-LICENSES.txt is older than core/Cargo.lock. Run scripts/licenses.py")
    sys.exit()

found = json.loads(subprocess.run(
    ["cargo", "metadata", "--locked", "--format-version", "1", "--filter-platform", "aarch64-apple-darwin"],
    cwd=ROOT / "core", check=True, capture_output=True, text=True).stdout)
packages, nodes = {p["id"]: p for p in found["packages"]}, {n["id"]: n for n in found["resolve"]["nodes"]}
used, left = set(), [found["resolve"]["root"]]
while left:
    crate = left.pop()
    if crate not in used:
        used.add(crate)
        # Neither what builds it nor what tests it.
        left += [d["pkg"] for d in nodes[crate]["deps"] if any(k["kind"] is None for k in d["dep_kinds"])]
used.discard(found["resolve"]["root"])

texts, missing = {}, []
for p in sorted((packages[c] for c in used), key=lambda p: (p["name"], p["version"])):
    name = f'{p["name"]} {p["version"]}'
    folder = pathlib.Path(p["manifest_path"]).parent
    files = sorted(f for f in folder.iterdir()
                   if f.is_file() and f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "COPYRIGHT", "UNLICENSE")))
    line = f'{name}, {p["license"] or "see below"}' + (f', {p["repository"]}' if p["repository"] else "")
    if not files:
        missing.append(line)
    for f in files:
        text = "\n".join(l.rstrip() for l in f.read_text(errors="replace").strip().splitlines())
        texts.setdefault(text, []).append(line)

parts = [f"Selancar's AI core uses these crates. Thank you to everybody who made them.\n{stamp}\n"]
if missing:
    parts.append("They name their license and bring no text of it. The one of MPL-2.0 is at https://mozilla.org/MPL/2.0/\n" + "\n".join(missing) + "\n")
for text, names in sorted(texts.items(), key=lambda t: t[1]):
    parts.append("=" * 80 + "\n" + "\n".join(dict.fromkeys(names)) + "\n\n" + text + "\n")
LIST.write_text("\n".join(parts))
print(f"{len(used)} crates, {len(texts)} texts, {len(missing)} without one")
