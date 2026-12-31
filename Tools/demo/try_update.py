"""Updates a test app from a server on 127.0.0.1. Started by scripts/try-update.sh, which says what it does."""
import http.server
import json
import os
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from pathlib import Path

from quick import QuickServer

ID = "com.akalstack.selancar.updatetest"
HOME = Path.home() / "Library"
#: Everything the test app leaves on this Mac. Nothing else has this name.
LEFT = [HOME / "Application Support" / ID, HOME / "Caches" / ID, HOME / "WebKit" / ID, HOME / "HTTPStorages" / ID,
        HOME / "Preferences" / f"{ID}.plist", HOME / "Saved Application State" / f"{ID}.savedState"]
TOOLS = next(Path(".build/artifacts").glob("*/Sparkle/bin"))
source = Path(os.environ.get("NUA_APP") or "build/Nua.app")
#: A version that is out already. The test then goes from exactly that one to `source`, and both keep their numbers.
published = Path(os.environ["NUA_OLD_APP"]) if os.environ.get("NUA_OLD_APP") else None
has_chromium = (source / "Contents/Frameworks/Chromium Framework.framework").exists()
only_first_day = "--first-day" in sys.argv
only_routines = "--routines" in sys.argv
only_kept = "--kept" in sys.argv
places = [part for part in sys.argv[1:] if not part.startswith("--")]
pictures = Path(places[0]) if places else None
# macOS starts the new version, and passes on that an app should quit, only for programs of the login session.
if subprocess.run(["launchctl", "managername"], capture_output=True, text=True).stdout.strip() != "Aqua":
    sys.exit("This runs outside of the login session, where no app can be updated. Start it in Terminal instead.")
#: Until 0.1.2 the file had the first name. An update has to keep it, because the Dock and other apps lead there.
BEFORE, AFTER = "Selancar.app", "Nua.app"
work = Path(tempfile.mkdtemp(prefix="nua-update-"))
site = work / "site"
if pictures:
    pictures.mkdir(parents=True, exist_ok=True)
requests, failures = [], []
mode = "whole"


def run(*command, **more):
    return subprocess.run([str(part) for part in command], check=True, capture_output=True, text=True, **more).stdout.strip()


class Done(Exception):
    """Nothing more to try."""


class Server(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        # The pretend AI of the test app. It is not there, and that is no question for an update.
        if self.path.startswith("/ai"):
            return self.send_error(404)
        requests.append((self.path, dict(self.headers)))
        if self.path.startswith("/page/"):
            data, kind = f"<title>Page {self.path[6:]}</title><h1>Page {self.path[6:]}</h1>".encode(), "text/html"
        else:
            file = site / urllib.parse.unquote(self.path.split("?")[0]).lstrip("/")
            if not file.is_file():
                return self.send_error(404)
            data, kind = file.read_bytes(), "application/octet-stream"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        try:
            if mode == "cut" and self.path.endswith(".dmg"):
                self.wfile.write(data[:len(data) // 2])
            elif mode == "slow" and self.path.endswith(".dmg"):
                for start in range(0, len(data), len(data) // 100):
                    self.wfile.write(data[start:start + len(data) // 100])
                    time.sleep(0.2)
            else:
                self.wfile.write(data)
        except OSError:
            pass
        self.close_connection = True

    def log_message(self, *_):
        pass


def version(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleShortVersionString"]


def build_number(app, made_up):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleVersion"] if published else made_up


OLD, NEW = (version(published), version(source)) if published else ("0.1.0", "0.2.0")


def make(origin, number, build, folder):
    app = folder / (BEFORE if folder.name == "A" else AFTER)
    run("cp", "-cR", origin, app)
    facts = app / "Contents/Info.plist"
    data = plistlib.loads(facts.read_bytes())
    data.update(CFBundleIdentifier=ID, CFBundleShortVersionString=number, CFBundleVersion=str(build),
                SUFeedURL=f"{address}/appcast.xml", SUPublicEDKey=public, NuaTestAI=f"{address}/ai")
    if published:
        # A release takes no orders from whoever starts it. This copy has to. Up to the first builds of 0.2.0 an app reads
        # both under the old name.
        data["NuaTakesOptions"] = data["SelancarTakesOptions"] = True
        data["SelancarTestAI"] = data["NuaTestAI"]
    facts.write_bytes(plistlib.dumps(data))
    run("scripts/sign.sh", app)
    return app


def publish(key):
    """Signs what is in the folder and writes the feed."""
    (site / "appcast.xml").unlink(missing_ok=True)
    run(TOOLS / "generate_appcast", "--ed-key-file", key, "--download-url-prefix", address + "/", site,
        env={**os.environ, "CFFIXED_USER_HOME": str(work)})


def processes(part="app"):
    found = subprocess.run(["pgrep", "-f", str(work / part)], capture_output=True, text=True).stdout.split()
    return [int(pid) for pid in found]


def start(steps, *more):
    return subprocess.Popen([str(app / "Contents/MacOS/Selancar"), *more, "--steps", steps],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)


def play(steps, wait=60, *more):
    process = start(steps, *more)
    try:
        return process.communicate(timeout=wait)[0]
    except subprocess.TimeoutExpired:
        process.kill()
        return "took too long: " + process.communicate()[0]


def stop(kind=signal.SIGTERM):
    for pid in processes():
        subprocess.run(["kill", f"-{int(kind)}", str(pid)], capture_output=True)
    until(lambda: not processes(), 10)


def until(condition, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if condition():
            return True
        time.sleep(0.2)
    return False


def check(name, is_true, detail=""):
    print(("ok    " if is_true else "FAIL  ") + name + (f"  ({detail})" if detail and not is_true else ""), flush=True)
    if not is_true:
        failures.append(name)


def fresh(has_seen_setup=True):
    """Version A, without anything from before."""
    global app
    stop()
    subprocess.run(["defaults", "delete", ID], capture_output=True)
    for path in LEFT:
        shutil.rmtree(path, ignore_errors=True) if path.is_dir() else path.unlink(missing_ok=True)
    shutil.rmtree(work / "app", ignore_errors=True)
    app = work / "app" / BEFORE
    app.parent.mkdir()
    run("cp", "-cR", work / "A" / BEFORE, app)
    if has_seen_setup:
        run("defaults", "write", ID, "hasSeenSetup", "-bool", "YES")


def first_day():
    """What a new person does: setup, import from the old browser, look around, update, and find everything again."""
    print("The first day of a new person")
    fresh(has_seen_setup=False)
    library = work / "library"
    run(sys.executable, "Tools/demo/browsers.py", library)
    arc = f"wait:1.6;{picture('day-1-welcome.png')}enter;wait:1.2;bring:Arc;wait:0.8;{picture('day-2-arc.png')}"
    # Bring, AI, apps, and the search engine, which is the one step that needs an answer. Then look and ready. With our own
    # Chromium there is one more after the first: where passwords are kept.
    steps = ["enter"] * (5 if has_chromium else 4) + ["searchEngine:DuckDuckGo;enter", "enter"]
    rest = "".join(f"{step};wait:1.2;{picture(f'day-{3 + n}-setup.png')}" for n, step in enumerate(steps))
    look = f"enter;wait:1.5;{picture('day-9-window.png')}open:{address}/page/first;wait:1.5;{picture('day-10-page.png')}"
    said = play(arc + rest + look + f"updateWait:40;wait:0.8;{picture('day-11-update.png')}updateNow;wait:20", 120,
                "--setup", "--browsers", library)
    check("a new person gets the update too", until(lambda: version(app) == NEW, 20) and until(processes, 20), said)
    time.sleep(3)
    saved = (LEFT[0] / "session.json").read_text().replace("\\/", "/")
    check("the page is back", f"{address}/page/first" in saved, saved[:300])
    check("the groups from Arc are back", len(json.loads(saved)) > 0 and "Work" in saved and "Weekend" in saved, saved[:300])
    quit_from_outside()
    said = play(f"wait:2;{picture('day-12-after.png')}quit", 30)
    check("setup does not come again", subprocess.run(["defaults", "read", ID, "hasSeenSetup"], capture_output=True, text=True).stdout.strip() == "1")


def kind():
    """How macOS lists the app: "Foreground" with windows and a Dock icon, "UIElement" with only the menu bar icon."""
    for pid in processes("app/.*/MacOS/Selancar"):
        said = subprocess.run(["lsappinfo", "info", str(pid)], capture_output=True, text=True).stdout
        if ' type="' in said:
            return said.split(' type="')[1].split('"')[0]
    return "nothing runs"


def quit_from_outside():
    """As another app asks for it."""
    said = subprocess.run(["osascript", "-e", f'quit app id "{ID}"'], capture_output=True, text=True).stderr
    check("another app can end it", until(lambda: not processes(), 10), said)
    stop()


def with_routines():
    """An update still gets in when Nua stays after quitting."""
    routine = "wait:2;ai:all;wait:1;routine:Morning mail|days|example.com|Read the mail;keep:on;wait:1;"
    print("An update gets in although routines go on after quitting")
    fresh()
    said = play(f"{routine}open:{address}/page/one;wait:1;updateWait:40;updateNow;wait:20", 90)
    check("restarting from the window puts it in place", until(lambda: version(app) == NEW, 20), said)
    check("it opened again with its windows", until(lambda: kind() == "Foreground", 20), kind())
    quit_from_outside()

    print("An update gets in while only the icon is there")
    fresh()
    run("defaults", "write", ID, "toldBackground", "-bool", "YES")
    process = start(f"{routine}updateWait:40;leave;wait:40")
    check("it stays with only the icon", until(lambda: kind() == "UIElement", 60), kind())
    check("it takes its place by itself", until(lambda: version(app) == NEW, 80), f"{version(app)}, {kind()}")
    check("it came back with only the icon", until(lambda: kind() == "UIElement", 20), kind())
    left = [path for path in LEFT[0].glob("AI/profiles/*/routines.json") if "Morning mail" in path.read_text()]
    check("the routine is still there", left)
    quit_from_outside()
    process.wait()


def is_whole():
    return subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], capture_output=True).returncode == 0


def shown_name():
    """What Finder and the Dock write below it, in the language of this Mac."""
    script = 'import Foundation; print(FileManager.default.displayName(atPath: CommandLine.arguments[1]))'
    (work / "name.swift").write_text(script)
    return run("swift", work / "name.swift", app)


def files_of_the_person():
    """What the app wrote itself. Chromium's caches and logs come and go."""
    return {str(path.relative_to(LEFT[0])) for path in LEFT[0].rglob("*")
            if path.is_file() and "Chromium" not in path.relative_to(LEFT[0]).parts and "lock" not in path.name.lower()}


def everything_is_kept():
    print("Everything the person has is still there under the new name")
    fresh()
    # The old version only gets the update in the second run, or one of these runs would already be the new one.
    run("defaults", "write", ID, "SUEnableAutomaticChecks", "-bool", "NO")
    said = play(f"open:{address}/page/keep;wait:2;run:toggleBookmark;wait:0.5;open:{address}/page/boat;wait:1.5;run:togglePin;wait:0.5;"
                f"open:{address}/page/sail;wait:1.5;open:{address}/page/reef;wait:1.5;group:1,2=Harbour;"
                "remember:Likes made-up harbours;keeptheme:Evening tide;"
                f"routine:Morning mail|days||Look at {address}/page/keep;profile:Second;wait:2;quit", 90)
    root = LEFT[0]
    before = files_of_the_person()
    links = root / "home/.local/bin"
    links.mkdir(parents=True)
    (links / "selancar").symlink_to(app / "Contents/Resources/Command/selancar")
    helper = app / "Contents/Helpers/selancar-mcp"
    check("the old version left something to keep, and quit by itself", len(before) > 5 and "took too long" not in said, said)
    run("defaults", "write", ID, "SUEnableAutomaticChecks", "-bool", "YES")
    said = play("updateCheck;updateWait:60;quit", 120)
    check("the new version is in place", until(lambda: version(app) == NEW, 40), f"{version(app)}, {said}")
    check("the file keeps its name, and there is no second one", [path.name for path in app.parent.iterdir()] == [BEFORE],
          list(app.parent.iterdir()))
    check("macOS shows the new name", shown_name() == "Nua", shown_name())
    until(lambda: not processes(), 20)
    said = play("wait:1;print;quit", 60)
    check("the first start says once that it is Nua now", "Selancar is now Nua" in said, said)
    said = play("wait:1;print;quit", 60)
    check("and never again", "Selancar is now Nua" not in said, said)
    lost = sorted(path for path in before - files_of_the_person())
    check("no file of the person is gone", not lost, lost)
    text = "\n".join(path.read_text(errors="ignore").replace("\\/", "/") for path in root.rglob("*")
                     if path.is_file() and "Chromium" not in path.relative_to(root).parts)
    for what, mark in [("tabs", "/page/sail"), ("groups", "Harbour"), ("pins", "/page/boat"), ("bookmarks and history", "/page/keep"),
                       ("memory of AI", "Likes made-up harbours"), ("themes", "Evening tide"), ("routines", "Morning mail"),
                       ("profiles", "Second")]:
        check(f"{what} are there", mark in text)
    settings = subprocess.run(["defaults", "read", ID, "hasSeenSetup"], capture_output=True, text=True).stdout.strip()
    check("the settings are the same", settings == "1")
    check("other AI apps still find the program they start", os.access(helper, os.X_OK))
    for name in ["selancar", "nua"]:
        link = links / name
        answer = subprocess.run([str(link), "--version"], capture_output=True, text=True).stdout.strip() if link.exists() else "missing"
        check(f"the command {name} works", answer == NEW, answer)


def picture(name):
    return f"shot:{pictures / name};" if pictures else ""


def small_update():
    print("Only what changed is loaded")
    run("hdiutil", "create", "-volname", "Nua", "-srcfolder", work / "A", "-format", "ULFO", site / f"Nua-{OLD}.dmg")
    publish(work / "key")
    fresh()
    requests.clear()
    run("defaults", "write", ID, "SUEnableAutomaticChecks", "-bool", "YES")
    said = play("updateCheck;updateWait:60;quit", 120)
    # Other programs on this Mac look at open ports too, and ask for "/". Only what an update can load counts.
    files = [path for path, _ in requests if path.endswith((".dmg", ".delta", ".zip"))]
    check("a small update is enough", until(lambda: version(app) == NEW, 20) and len(files) == 1 and files[0].endswith(".delta"),
          f"{files} {said}")
    check("and the result is whole", is_whole())


server = QuickServer(("127.0.0.1", 0), Server)
threading.Thread(target=server.serve_forever, daemon=True).start()
address = f"http://127.0.0.1:{server.server_port}"
app = work / "app" / BEFORE
try:
    for name in ["A", "B", "site", "stage"]:
        (work / name).mkdir()
    public = run("swift", "scripts/update-key.swift", work / "key")
    run("swift", "scripts/update-key.swift", work / "other-key")
    make(published or source, OLD, build_number(published, 1), work / "A")
    make(source, NEW, build_number(source, 2), work / "B")
    good = site / f"Nua-{NEW}.dmg"
    run("hdiutil", "create", "-volname", "Nua", "-srcfolder", work / "B", "-format", "ULFO", good)
    whole = good.read_bytes()
    publish(work / "key")
    feed = (site / "appcast.xml").read_bytes()
    check("the feed is signed", b"sparkle-signatures" in feed or b"edSignature" in feed)

    if only_first_day or not has_chromium and not only_routines:
        first_day()
    if only_first_day:
        raise Done
    if not has_chromium:
        with_routines()
    if only_routines:
        raise Done
    if only_kept:
        everything_is_kept()
        raise Done
    print("A becomes B by itself")
    fresh()
    pages = f"open:{address}/page/one;wait:1;open:{address}/page/two;wait:1;restore:new;"
    said = play(pages + "updateWait:40;wait:0.5;look:dark;wait:0.6;" + picture("update-ready-dark.png") + "look:light;wait:0.6;"
                + picture("update-ready-light.png") + "options:updates;wait:1;" + picture("update-settings-window.png").replace(
                    "shot:", "shotSettings:") + "updateNow;wait:20", 90)
    check("it loads without a question", f'ready("{NEW}")' in said, said)
    check("the new version is in place", until(lambda: version(app) == NEW, 20), version(app))
    check("it opened again by itself", until(processes, 20))
    time.sleep(3)
    saved = json.loads((LEFT[0] / "session.json").read_text())
    check("both tabs are back, although it starts with a new tab otherwise",
          json.dumps(saved).replace("\\/", "/").count(address + "/page/") >= 2, json.dumps(saved)[:300])
    check("the new version is whole", is_whole())
    asked = [request for request in requests if request[0].startswith("/appcast")]
    check("the question for updates says nothing about the Mac", bool(asked) and all(
        path == "/appcast.xml" and facts["Accept-Language"] == "en" for path, facts in asked), asked)
    # The counter in front of our downloads reads the version from here, see counter/worker.js.
    check("it says which version asks, as every time before", all(
        re.fullmatch(rf"\S.*/{re.escape(OLD)} Sparkle/[\d.]+", facts.get("User-Agent", "")) for _, facts in asked), asked)
    print("      it sends: " + ", ".join(f"{name}: {value}" for name, value in asked[0][1].items()))

    print("It is installed when the person only quits")
    fresh()
    said = play("updateWait:40;quit", 60)
    check("it is there after quitting", until(lambda: version(app) == NEW, 30), said)
    time.sleep(1)
    check("it does not open again", not processes())
    if has_chromium:
        if published:
            everything_is_kept()
            small_update()
        raise Done

    print("Turned off, it only looks when asked")
    fresh()
    run("defaults", "write", ID, "SUEnableAutomaticChecks", "-bool", "NO")
    run("defaults", "write", ID, "SUAutomaticallyUpdate", "-bool", "NO")
    requests.clear()
    said = play("wait:5;print;quit", 30)
    check("it stays silent", not requests, requests)
    said = play("updateCheck;updateWait:30;updateNow;wait:20", 60)
    check("asked, it updates too", until(lambda: version(app) == NEW, 20) and until(processes, 10), said)

    print("A swapped file is refused")
    fresh()
    good.write_bytes(whole[:-200] + bytes(byte ^ 1 for byte in whole[-200:]))
    said = play("updateCheck;updateWait:30;options:updates;wait:0.6;" + picture("update-refused.png").replace("shot:", "shotSettings:") + "quit", 60)
    check("it says that it was not genuine", "not genuine" in said, said)
    check("version A stays, and is whole", version(app) == OLD and is_whole())
    good.write_bytes(whole)

    print("A feed signed by somebody else is refused")
    fresh()
    publish(work / "other-key")
    said = play("updateCheck;updateWait:30;quit", 60)
    check("nothing is installed", "problem" in said and version(app) == OLD and is_whole(), said)
    (site / "appcast.xml").write_bytes(feed)

    print("A download that breaks off does no harm")
    fresh()
    mode = "cut"
    said = play("updateCheck;updateWait:30;quit", 60)
    check("it says so, and version A stays", "problem" in said and version(app) == OLD and is_whole(), said)
    mode = "slow"
    process = start("wait:30")
    check("it loads again", until(lambda: any(path.endswith(".dmg") for path, _ in requests[-1:]), 20))
    time.sleep(2)
    stop(signal.SIGKILL)
    check("killed in the middle, version A is whole", version(app) == OLD and is_whole())
    mode = "whole"
    said = play("updateCheck;updateWait:30;quit", 60)
    check("the next try works", until(lambda: version(app) == NEW, 20), said)

    small_update()
except Done:
    pass
finally:
    stop(signal.SIGKILL)
    server.shutdown()
    subprocess.run(["defaults", "delete", ID], capture_output=True)
    for path in LEFT:
        shutil.rmtree(path, ignore_errors=True) if path.is_dir() else path.unlink(missing_ok=True)
    shutil.rmtree(work, ignore_errors=True)
print("All good" if not failures else f"{len(failures)} failed")
sys.exit(1 if failures else 0)
