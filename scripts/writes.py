#!/usr/bin/env python3
"""Counts what Selancar writes to the disk, for each of its processes and files, on empty data of its own.

  scripts/writes.py [first] [again] [idle] [browsing] [video] [ai] [--seconds 60] [--app build/chromium-arm64/Selancar.app]

first     the first start on empty data, with one page. Chromium loads parts of it from the internet then, once
again     the next start on the same data, from its first moment
idle      20 tabs that nobody touches
browsing  another page of a public site every ten seconds, scrolled. Needs the internet
video     a video of YouTube, without sound. Needs the internet
ai        a pretend AI that opens, reads, scrolls and clicks the whole time, with Replay on

All but "first" begin with a copy of the data "first" left, so they show an ordinary day. The scenes run side by side.

"asked" is what a process gave to macOS to write, "disk" is what macOS brought to the disk for it so far. For the names of the
files the folders are looked at twice a second, so these are close and not exact: a file that was replaced counts as a whole,
and one that was changed inside counts with what it grew by.
"""
import argparse
import concurrent.futures
import ctypes
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent.parent
LIB = ctypes.CDLL("/usr/lib/libproc.dylib")
SITES = """en.wikipedia.org/wiki/Wind_wave www.bbc.com/news developer.mozilla.org/en-US/docs/Web/CSS/grid www.theguardian.com/international
news.ycombinator.com github.com/chromium/chromium www.nationalgeographic.com stackoverflow.com/questions www.nasa.gov www.allrecipes.com
openstreetmap.org/#map=12/-8.8/115.1 www.reuters.com archive.org www.python.org www.imdb.com www.apple.com/mac www.weather.gov
www.gutenberg.org www.wired.com www.booking.com www.ikea.com arstechnica.com www.npr.org commons.wikimedia.org/wiki/Main_Page
www.nature.com www.rust-lang.org www.kompas.com www.detik.com www.tokopedia.com www.lonelyplanet.com""".split()


# As long as the pretend AI needs for one task.
ROUND = 110


def written(pid):
    """(asked, disk) of a process in bytes. rusage_info_v4 is an id of 16 bytes and then numbers of 8."""
    data = (ctypes.c_uint64 * 64)()
    return (data[2 + 27], data[2 + 17]) if LIB.proc_pid_rusage(pid, 4, ctypes.byref(data)) == 0 else None


def family(root):
    """Every process that comes from this one, with the kind Chromium gives it."""
    lines = subprocess.run(["ps", "-axo", "pid=,ppid=,command="], capture_output=True, text=True).stdout.splitlines()
    rows = [line.split(None, 2) for line in lines]
    found, more = {root: "Selancar"}, True
    while more:
        more = False
        for pid, parent, *command in rows:
            if int(parent) in found and int(pid) not in found:
                words = command[0] if command else ""
                kind = re.search(r"--utility-sub-type=(\S+)", words) or re.search(r"--type=(\S+)", words)
                found[int(pid)] = kind[1].split(".mojom")[0] if kind else os.path.basename(words.split(" --")[0])[:40]
                more = True
    return found


class Folder:
    """Which files change, and by how much."""

    def __init__(self, place):
        self.place, self.files, self.sizes = place, {}, {}
        self.look()
        self.sizes = {}

    def look(self):
        stack = [str(self.place)]
        while stack:
            try:
                entries = list(os.scandir(stack.pop()))
            except OSError:
                continue
            for entry in entries:
                try:
                    if entry.is_dir(follow_symlinks=False):
                        stack.append(entry.path)
                        continue
                    facts = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                now, old = (facts.st_ino, facts.st_size, facts.st_mtime_ns), self.files.get(entry.path)
                if now == old:
                    continue
                self.files[entry.path] = now
                grown = facts.st_size - (old[1] if old and old[0] == now[0] else 0)
                self.note(entry.path, max(grown, 0))

    def note(self, path, size):
        name = re.sub(r"[0-9a-fA-F]{8}[-0-9a-fA-F]{8,}|[0-9a-f]{16}_\d|\b\d{4,}\b", "*", os.path.relpath(path, self.place))
        name = re.sub(r"(Cache_Data|Code Cache/\w+|GPUCache|CacheStorage|IndexedDB|Local Storage|Service Worker|replays)/.*\.?(?<!steps\.json)$", r"\1/…", name)
        times, total = self.sizes.get(name, (0, 0))
        self.sizes[name] = (times + 1, total + size)


def steps_of(scene, seconds, pages):
    """The steps that make everything ready with the seconds they take, and the steps that are measured."""
    if scene in ("first", "again"):
        return f"open:{pages}/waves;", 0, ""
    if scene == "idle":
        return " ".join(f"background:{pages}/page/{n}; wait:0.5;" for n in range(19)) + f"open:{pages}/waves;", 30, ""
    if scene == "video":
        return "open:https://www.youtube.com/watch?v=aqz-KE-bpKQ;", 15, f"wait:{seconds - 5}; value:document.querySelector('video')?.currentTime;"
    if scene == "browsing":
        count = int(seconds // 10) + 1
        turns = [f"open:https://{SITES[n % len(SITES)]}; wait:4; scroll:-900; wait:2; scroll:-900; wait:4;" for n in range(count)]
        return "", 5, " ".join(turns)
    asks = "".join(f"ask:go through all the pages, part {n + 1}; wait:{ROUND};" for n in range(int(seconds // ROUND) + 1))
    return f"open:{pages}/waves;", 6, asks


def tell(api, seconds, pages):
    """What the pretend AI does: a step about every two seconds, with a few words, as real ones do. A task has 60 steps at most."""
    say = "I look at this page now and compare what it says about the waves, the wind and the tide with the ones before. "
    body = []
    for part in range(int(seconds // ROUND) + 1):
        for n in range(17):
            page = {"call": "open_page", "args": {"url": f"{pages}/page/{part * 17 + n}"}}
            look = {"call": "find_in_page", "args": {"text": f"wave {n}"}}
            body += [{**step, "text": say, "slow": 0.06} for step in (page, {"call": "read_page", "args": {}}, look)]
        body.append({"text": "That was all of this part."})
    for path, data in (("reset", b"null"), ("say", json.dumps(body).encode())):
        urllib.request.urlopen(urllib.request.Request(f"{api}/{path}", data), timeout=5).read()


def measure(scene, app, seconds, port, ai, used=None, keep=None):
    pages = f"http://shore.example:{port}"
    data = pathlib.Path(tempfile.mkdtemp(prefix=f"selancar-writes-{scene}-"))
    if used:
        shutil.copytree(used, data, dirs_exist_ok=True, symlinks=True)
    ready, wait, steps = steps_of(scene, seconds, pages)
    command = [
        f"{app}/Contents/MacOS/Selancar", "--data", str(data), "--mute-audio", "--disable-backgrounding-occluded-windows",
        "--autoplay-policy=no-user-gesture-required", f"--host-resolver-rules=MAP *.example 127.0.0.1",
        "--steps", f"wait:3; {ready} wait:{wait}; {steps} wait:{seconds + 60}; quit"]
    if scene == "ai":
        tell(ai, seconds, pages)
        command += ["--ai-api", f"{ai}/v1"]
    began = time.monotonic()
    log = open(data.with_suffix(".log"), "w")
    process = subprocess.Popen(command, stdout=log, stderr=log, start_new_session=True)
    try:
        start = began + (0.5 if scene in ("first", "again") else 3 + wait + (10 if scene == "idle" else 0))
        time.sleep(start - time.monotonic())
        assert process.poll() is None, f"{scene}: Selancar ended, see {log.name}"
        folder = Folder(data)
        first, last, kinds = {}, {}, family(process.pid)
        for pid in kinds:
            first[pid] = last[pid] = (written(pid) or (0, 0)) if scene not in ("first", "again") else (0, 0)
        turn = 0
        while time.monotonic() < start + seconds:
            if turn % 4 == 0:
                kinds.update(family(process.pid))
            for pid in kinds:
                # One that began meanwhile counts from its start.
                last[pid] = written(pid) or last.get(pid, (0, 0))
            folder.look()
            turn += 1
            time.sleep(0.5)
        assert process.poll() is None, f"{scene}: Selancar ended, see {log.name}"
        said = re.search(r"currentTime = ([\d.]+)", pathlib.Path(log.name).read_text(errors="replace"))
        if scene == "video":
            assert said and float(said[1]) > seconds / 2, f"the video did not play: {said and said[1]}"
        for pid in kinds:
            last[pid] = written(pid) or last.get(pid, (0, 0))
        extra = {}
        if scene == "ai":
            chats = [json.loads(p.read_text()) for p in data.rglob("steps.json")]
            extra = {"steps": sum(len(c) for c in chats), "pictures": sum(1 for p in data.rglob("replays/**/*.*") if p.suffix in (".heic", ".jpg"))}
        by_kind = {}
        for pid, kind in kinds.items():
            now, then = last.get(pid, (0, 0)), first.get(pid, (0, 0))
            asked, disk = by_kind.get(kind, (0, 0))
            by_kind[kind] = (asked + now[0] - then[0], disk + now[1] - then[1])
        return {"scene": scene, "seconds": seconds, "processes": by_kind, "files": folder.sizes, **extra}
    finally:
        try:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(15)
        except (ProcessLookupError, subprocess.TimeoutExpired):
            process.kill()
        if keep:
            shutil.copytree(data, keep, dirs_exist_ok=True, symlinks=True)
        shutil.rmtree(data, ignore_errors=True)


def show(result):
    mb = lambda size: f"{size / 1e6:9.2f} MB"
    print(f"\n{result['scene']}, {result['seconds']:.0f} s" + "".join(f", {result[k]} {k}" for k in ("steps", "pictures") if k in result))
    print("  processes                                     asked         disk")
    for kind, (asked, disk) in sorted(result["processes"].items(), key=lambda p: -p[1][0]):
        if asked or disk:
            print(f"  {kind:38}{mb(asked)} {mb(disk)}")
    is_engine = lambda name: name.startswith("Chromium/")
    for title, test in (("Selancar's own files", lambda n: not is_engine(n)), ("Chromium's profile and cache", is_engine)):
        files = {name: value for name, value in result["files"].items() if test(name)}
        print(f"  {title}: {mb(sum(size for _, size in files.values())).strip()}")
        for name, (times, size) in sorted(files.items(), key=lambda f: (-f[1][1], -f[1][0]))[:9]:
            print(f"    {name[-66:]:66} {times:5} x {mb(size)}")
    sys.stdout.flush()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenes", nargs="*")
    parser.add_argument("--seconds", type=float, default=60)
    parser.add_argument("--app", default="build/chromium-arm64/Selancar.app")
    parser.add_argument("--port", type=int, default=8151)
    parser.add_argument("--json")
    given = parser.parse_args()
    os.chdir(HERE)
    api = f"http://127.0.0.1:{given.port + 1}"
    servers = [
        subprocess.Popen([sys.executable, "-B", "Tools/demo/server.py", str(given.port)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL),
        subprocess.Popen([sys.executable, "-B", "Tools/demo/pretend_ai.py", str(given.port + 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)]
    try:
        time.sleep(1)
        scenes = given.scenes or ["first", "again", "idle", "browsing", "video", "ai"]
        used = pathlib.Path(tempfile.mkdtemp(prefix="selancar-writes-used-"))
        # Chromium asks for its parts after about a minute.
        first = measure("first", os.path.abspath(given.app), 150, given.port, api, keep=used)
        if "first" in scenes:
            show(first)
            scenes = [scene for scene in scenes if scene != "first"]
        # Bytes do not depend on what else the Mac does, so the scenes run side by side, each with data of its own.
        with concurrent.futures.ThreadPoolExecutor(max(1, len(scenes))) as pool:
            work = [pool.submit(measure, scene, os.path.abspath(given.app), given.seconds, given.port, api, used) for scene in scenes]
            results = [one.result() for one in work]
        for result in results:
            show(result)
        results.insert(0, first)
        if given.json:
            pathlib.Path(given.json).write_text(json.dumps(results, indent=1))
    finally:
        for server in servers:
            server.kill()
        if "used" in locals():
            shutil.rmtree(used, ignore_errors=True)


if __name__ == "__main__":
    main()
