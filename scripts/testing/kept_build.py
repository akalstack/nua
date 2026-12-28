#!/usr/bin/env python3
"""Lets a build on GitHub go on from the one that was kept, instead of beginning anew.

    kept_build.py             before the build, once the kept .build is back

A checkout gives every file the time of the checkout, so the compiler would take all of them for changed. What has the same
content as in the kept build gets back the time it had there. Everything else keeps its new time and is compiled again, with
all that depends on it. Nothing is guessed: a file that is not in the list, or differs in one byte, counts as changed.
"""
import hashlib
import json
import os
import subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
# What the compiler reads. The second line is made from the core and not in git.
INPUTS = ["Sources", "Tests", "Package.swift", "Package.resolved", "chromium/selancar/public", "core/SelancarAI/Package.swift", "core/SelancarAI/Sources"]
MADE = ["core/SelancarAI/SelancarAIFFI.xcframework", "core/SelancarAI/Sources"]


def inputs(root):
    """All files that go into the build, without links."""
    tracked = subprocess.run(["git", "ls-files", "-z", "--", *INPUTS], cwd=root, capture_output=True, text=True, check=True).stdout.split("\0")
    made = [os.path.relpath(os.path.join(folder, name), root) for start in MADE for folder, _, names in os.walk(os.path.join(root, start)) for name in names]
    return sorted({path for path in tracked + made if path and os.path.isfile(os.path.join(root, path)) and not os.path.islink(os.path.join(root, path))})


def give_back_times(root=ROOT):
    """Returns how many files are as they were, and how many are new or changed."""
    kept_list = os.path.join(root, ".build/kept-inputs.json")
    try:
        with open(kept_list) as file:
            kept = json.load(file)
    except (OSError, ValueError):
        kept = {}
    now, same = {}, 0
    for path in inputs(root):
        whole = os.path.join(root, path)
        with open(whole, "rb") as file:
            content = hashlib.sha256(file.read()).hexdigest()
        if path in kept and kept[path][0] == content:
            same += 1
            os.utime(whole, ns=(kept[path][1], kept[path][1]))
        elif kept:
            # It may have come out of a cache with a time from before the kept build.
            os.utime(whole)
        now[path] = [content, os.stat(whole).st_mtime_ns]
    os.makedirs(os.path.dirname(kept_list), exist_ok=True)
    with open(kept_list, "w") as file:
        json.dump(now, file)
    return same, len(now) - same


if __name__ == "__main__":
    same, other = give_back_times()
    print(f"{same} files are as in the kept build, {other} are new or changed.")
