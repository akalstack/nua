# Stage 4C: AI in every window, AI for each profile, and routines in the background

What was built, what was chosen, what was measured and what was not tested. The plan is [section 2](PLAN.md#routines), "Running in the background" and "Profiles and AI".

## Design

**Before:** one window owned everything about AI: the core, the hands that work in pages, and the list of chats. They all looked up tabs in that one window.

**Now there are three levels,** and each thing lives on the one it belongs to:

| Level | How many | What lives there |
| --- | --- | --- |
| The core (`AICore`, in Rust `Core`) | One for the app, with one lock on its folder | Who can answer: AI apps, logins, API keys, models, favorites. The switches. How many runs work at once |
| A profile (`ProfileAI`, in Rust `Engine`) | One for each profile | Chats, allowed sites, connectors, routines and their runs, and the hands that work in pages |
| A window (`ShellModel`) | Any number | Tabs, and what is in view |

- **Apart by construction.** The core of a profile gets an object for the browser that only knows the windows of that profile, and a folder of its own. It has no way to name a tab, a chat or a connector of another profile, so there is no check that could be forgotten.
- **A chat belongs to its tab.** Tabs have names that are unique in the whole app. Where a chat or a run is, is looked up from its tab each time and never remembered as "the window". So a tab that moves to another window takes its chat and its running work with it, without anything being told.
- **A window is never needed.** A run whose window closes goes on in another window of the profile. Without one, it goes on in a place without a window, which exists only while something works there.
- **A private window** has a core of its own in a temporary folder, as before.

**On the disk**

```
AI/in-use                      the lock
AI/shared.json                 what all profiles share
AI/layout.json                 which arrangement this is
AI/profiles/<profile>/         chats/, settings.json, routines.json
AI/before-profiles/            the old files, for three days after the move
```

**Moving older data.** Everything is copied into the folder of the first profile and checked. Only then `layout.json` says that it is done. Before that, a crash begins again from the old files. After it, the old files wait in `before-profiles` for three days. A chat that is deleted meanwhile is deleted there too.

## Routines after quitting

Without a window there is one small object, `Background`, and nothing else: no window, no menu bar of the app, no Dock icon and no page.

| Situation | What happens |
| --- | --- |
| Command-Q or Quit in the Dock | With the switch on and a routine that runs by itself, the windows go and the icon stays. Otherwise Selancar ends |
| The last window closes | Selancar stays in the Dock since 2026-12-28, as apps of the Mac do. Routines, downloads and notifications go on, and a click in the Dock brings the window back with its tabs |
| The first time | One note says that routines keep running, with **Keep Running** and **Quit Completely** |
| Option-Command-Q, or **Quit Completely** in the icon's menu | Selancar ends |
| macOS logs out, restarts or shuts down | Selancar ends at once and asks nothing. An open question or sheet does not hold it up |
| Another app asks Selancar to quit | It ends. Only the person can mean "go on" |
| Nothing needs the icon any more | Selancar ends by itself, after the last run and the last download |
| An update is ready | It is installed between runs, and only the icon comes back |
| It was opened again, a link or a card was clicked | Every window comes back first, as after a restart |
| The Mac sleeps | Nothing. Selancar never wakes it. A missed run starts once after waking up |
| It crashes in the background | It does not start by itself. At the next start, a run that had not done anything yet begins again once |

**Choices**
- **Open at login** uses `SMAppService`. macOS keeps the choice, so Selancar asks macOS each time and never remembers its own answer. It knows a start at login from the event macOS sends with it.
- **`LSUIElement` was set in Info.plist until 2026-12-29.** It kept the Dock icon away at login, and also kept Selancar behind other apps when somebody opened it. Now it is a usual app, and only an unseen start leaves the Dock, see `Front.swift`.
- **The icon is a template picture**, so macOS colors it for light, dark and tinted menu bars. A small dot means that a routine works, a mark with "!" that one needs an answer. It never moves.
- **Pause** holds for all profiles and stays after a restart. A click still starts a routine. The page of routines says it too, with **Resume**.
- **The note and the question about downloads open outside of the answer to macOS.** Inside of it, they held up a logout. This was found by playing the logout to the app.

## Measured

On this Mac (Apple silicon, 16 GB), a debug build, with one routine a day:

| Without a window | Processor | Wakeups | Memory |
| --- | --- | --- | --- |
| Started at login, after one run, 55 seconds | 0 ms | 0 | 21 MB |
| After Command-Q, 40 seconds | 17 ms (0.04 %) | 19 | 38 MB |

After the run, WebKit's network and graphics processes stayed with 14 MB and 0.01 % together. The process of the page was gone.

## What Chromium needs for the same

Only WebKit was tried at first. All four points are settled now:

- **Memory with only the icon there**, measured on 2026-12-27 in a debug build with one routine, about 20 seconds after the last window closed. The bridge holds the profile until the app quits, so its processes stay: 185 MB together, of which the app has 109, the graphics process 29, and the network and storage processes 19. Two empty page processes keep 28. With a window and one page it was 227 MB. That is about 130 MB more than with WebKit. Letting go of the profile between two runs would save most of it, but opening it again takes time, so it stays for now.
- **Chromium does not end the app** when its last window is gone and the icon stays.
- **Pages of a run have no window.** Chromium does not slow them while AI works there: 26 timers and 60 frames a second, as in a window. Such a page is read, typed into, scrolled, clicked and pictured. `make test ONLY=engine/hidden` tries it.
- **"Opened again"** from the Dock or Finder brings the window and its page back.

## Tested

- Windows: two answer at once, a tab moves with a running answer, a window closes in the middle, and a run goes on in another window or in none.
- Profiles: a hostile AI looks for tabs, history and chats of another profile, by name and by number, with and without windows. Data of the version before was moved in a test, with a crash at each step, and once in the real app.
- Background, in the real app: start at login with a missed run, logout with a window, with an open sheet, with the note open and with only the icon, another app that quits Selancar, and a process killed in the middle of a run. It ran again once.
- One small real task with Claude Code went through: it read a page and pressed one button.
- **Open at login** was registered with macOS once, for a build with a test name, and taken out again. Nothing of it is left on this Mac.
- **Real updates** with `scripts/try-update.sh`, also with **Keep routines running after I quit** on. From a window the new version opens with its windows. With only the icon there, it goes in by itself, comes back as only the icon, and the routine is still there. Another app can still end Selancar. The script failed on this Mac for some hours on 2026-12-23, with builds from before the changes to quitting too: after a crash of the login session, commands ran outside of it, and macOS starts and ends no app from there. It now says so.

**Only partly tested**
- **The film and the last pictures** were made by the app from its own windows, because the Mac was locked and screen recording was not allowed in that session. They show no menu bar and nothing of other apps. The icon itself was pictured earlier.
- **A tab with only a chat** does not come back as a tab after the background, unless words are unsent. That is the rule for every restart. The chat is in the list.
- A real login, logout, shutdown, sleep and fast user switching. The events were played to the app, because the Mac was not to be restarted.
- The icon in a real menu bar. The screen was locked, so its menu was photographed, but not the icon beside others.
