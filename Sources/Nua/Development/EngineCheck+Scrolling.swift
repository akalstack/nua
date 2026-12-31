import AppKit
import SelancarCore
import SelancarEngine

/// Two fingers on a page always move it: right after it loaded, after a change of tabs, and after everything that can lie over
/// it is gone. The events are made up and go the way of real ones, through the window, but the pointer of the person stays.
extension EngineCheck {
    /// What one scroll led to.
    private struct Scrolled {
        /// What lies on top there, when that is not the page.
        var cover: String?
        /// The window took the event for itself.
        var isTaken = false
        /// How long until the page said that something moved. Nil when nothing did.
        var after: Double?
        /// When the page heard of it. Its own code may hold up the movement after that.
        var arrived: Double?
        /// How long the page took to answer at all, just before.
        var answered = 0.0
        /// Nothing at this place can scroll, so nothing was tried.
        var isShort = false
        /// What the page is by its own word: hidden or not, and its size.
        var state = ""

        var isFine: Bool { isShort || after != nil }
        var words: String {
            if isShort { return "nothing to scroll" }
            let time = after.map { String(format: "moved after %.0f ms", $0 * 1000) } ?? "DID NOT MOVE"
            let heard = arrived.map { String(format: " (heard after %.0f)", $0 * 1000) } ?? ""
            let slow = answered > 0.25 ? String(format: ", the page answered after %.0f ms", answered * 1000) : ""
            return time + heard + slow + (cover.map { ", below \($0)" } ?? "") + (isTaken ? ", taken by the window" : "")
                + (after == nil ? ", page: \(state)" : "")
        }
    }

    /// Like a trackpad: it begins, moves and ends, and each part says so.
    private func fingers(_ distance: Int64, _ phase: Int64, at point: CGPoint) -> NSEvent? {
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(distance), wheel2: 0, wheel3: 0)
        else { return nil }
        let onScreen = window.convertPoint(toScreen: point)
        event.location = CGPoint(x: onScreen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - onScreen.y)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        return NSEvent(cgEvent: event)
    }

    private func scroll(_ page: PageModel? = nil) async -> Scrolled {
        let page = page ?? self.page, view = page.engine.view, asked = CACurrentMediaTime()
        var result = Scrolled()
        let said = await say(
            """
            const at = document.elementFromPoint(innerWidth / 2, innerHeight / 2);
            const moves = e => { const s = getComputedStyle(e); return e.scrollHeight > e.clientHeight + 40 && /auto|scroll/.test(s.overflowY); };
            const root = document.scrollingElement || document.documentElement;
            let can = root.scrollHeight > innerHeight + 40 && ![root, document.body].some(e => e && getComputedStyle(e).overflowY === 'hidden');
            for (let e = at; e && e !== root; e = e.parentElement) if (moves(e)) can = true;
            if (!window.selancarScrolls) { window.selancarScrolls = { n: 0, wheel: 0, scroll: 0, frames: 0 };
              const at = () => performance.timeOrigin + performance.now(), said = selancarScrolls;
              addEventListener('scroll', () => { said.n++; said.scroll ||= at(); }, true);
              addEventListener('wheel', () => { said.wheel ||= at(); }, { capture: true, passive: true });
            }
            Object.assign(window.selancarScrolls, { wheel: 0, scroll: 0 });
            const down = root.scrollTop + innerHeight < root.scrollHeight - 40 || root.scrollTop < 40;
            return [selancarScrolls.n, can, down, document.visibilityState, innerWidth + 'x' + innerHeight].join('|')
            """, page)
        result.answered = CACurrentMediaTime() - asked
        let parts = said.components(separatedBy: "|")
        guard parts.count == 5, let before = Int(parts[0]) else {
            // Another page comes in this very moment.
            result.isShort = true
            return result
        }
        result.state = parts[3] + " " + parts[4]
        guard parts[1] == "true" else {
            result.isShort = true
            return result
        }
        let point = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        guard let content = window.contentView else { return result }
        let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        if hit?.isDescendant(of: view) != true {
            let place = window.stage.convert(point, from: nil)
            result.cover = "\(window.stage.layer(at: place).map { "\($0)" } ?? "nothing") \(hit.map { "\(type(of: $0))" } ?? "")"
        }
        let sent = Date.now.timeIntervalSince1970 * 1000
        let distance: Int64 = parts[2] == "true" ? -20 : 20, start = CACurrentMediaTime()
        for (index, phase) in ([1] + [Int64](repeating: 2, count: 6) + [4]).enumerated() {
            guard let event = fingers(phase == 4 ? 0 : distance, phase, at: point) else { continue }
            if window.swipe.takes(event, in: window, at: point) { result.isTaken = true } else { hit?.scrollWheel(with: event) }
            if index < 7 { await pause(0.012) }
        }
        while CACurrentMediaTime() - start < 3 {
            if let now = Int(await say("return String(window.selancarScrolls ? selancarScrolls.n : -1)", page)), now != before {
                // Another document came in the middle, which has its own count.
                if now < before { return await scroll(page) }
                let times = await say("return selancarScrolls.wheel + '|' + selancarScrolls.scroll", page)
                    .components(separatedBy: "|").compactMap(Double.init)
                if times.count == 2, times[0] > 0 { result.arrived = (times[0] - sent) / 1000 }
                result.after = times.count == 2 && times[1] > 0 ? (times[1] - sent) / 1000 : CACurrentMediaTime() - start
                break
            }
            await pause(0.01)
        }
        return result
    }

    /// Each of these lies over the page or beside it, and is gone again.
    func scrolling() async {
        await show("waves")
        let first = store.activeID
        store.open(pages.appending(path: "waves"), from: .keyboard)
        _ = await wait { !self.page.isLoading && self.page.title != "" }
        await page.engine.didRenderCurrentSize()
        let second = store.activeID
        func expect(_ name: String) async {
            let result = await scroll()
            check("the page scrolls \(name)", result.isFine && !result.isShort && result.cover == nil, result.words)
        }
        await expect("after it loaded")
        let frame = window.frame
        let covers: [(String, () -> Void, () -> Void)] = [
            ("the address bar", { self.shell.openBar(.address, from: .keyboard) }, { self.shell.closeBar(from: .keyboard) }),
            ("the command window", { self.shell.openBar(.commands, from: .keyboard) }, { self.shell.closeBar(from: .keyboard) }),
            ("the find bar", { self.shell.openFind() }, { self.shell.closeFind() }),
            (
                "the panel of the site", { self.shell.toggleSitePanel(from: .keyboard) },
                { self.shell.toggleSitePanel(from: .keyboard) }
            ),
            (
                "the sidebar was closed", { self.shell.toggleSidebar(from: .keyboard) },
                { self.shell.toggleSidebar(from: .keyboard) }
            ),
            (
                "the sidebar slid out",
                {
                    self.shell.toggleSidebar(from: .keyboard)
                    self.shell.setPeeking(true, from: .keyboard)
                },
                {
                    self.shell.setPeeking(false, from: .keyboard)
                    self.shell.toggleSidebar(from: .keyboard)
                }
            ),
            ("the tabs were on top", { self.shell.look.set(.horizontal) }, { self.shell.look.set(.vertical) }),
            (
                "another tab", { if let first { self.store.select(first, from: .pointer) } },
                { if let second { self.store.select(second, from: .pointer) } }
            ),
            (
                "a new tab", { self.store.openNewTab(from: .keyboard) },
                { self.shell.closeTabs([self.store.activeID!], from: .keyboard) }
            ),
            ("a notice", { self.shell.notify(Notice(text: "Something was put away", action: ("Undo", {}))) }, {}),
            // Real full screen takes the whole display, so it is a part of its own: "fullscreen".
            (
                "the window was as large as the screen",
                { self.window.setFrame(self.window.screen?.frame ?? frame, display: true) },
                { self.window.setFrame(frame, display: true) }
            ),
        ]
        for (name, open, close) in covers {
            open()
            await pause(0.25)
            close()
            if store.activeID != second, let second { store.select(second, from: .pointer) }
            // At once, while the last of it still moves away, and at rest.
            let early = await scroll()
            await pause(0.5)
            let late = await scroll()
            check(
                "the page scrolls after \(name)", early.isFine && late.isFine && late.cover == nil && !late.isShort,
                "at once: \(early.words); at rest: \(late.words)")
        }
        // The hand lets go where nobody hears it. The next scroll on the page is its own.
        let list = CGPoint(x: 60, y: window.stage.bounds.midY)
        for phase in [Int64(1), 2, 2, 2] {
            if let event = fingers(-20, phase, at: list) { _ = window.swipe.takes(event, in: window, at: list) }
        }
        await expect("after a gesture on the sidebar that never ended")
        // Quick changes back and forth, as with a held key.
        for _ in 0..<10 {
            for id in [first, second].compactMap({ $0 }) {
                store.select(id, from: .keyboard)
                await pause(0.03)
            }
        }
        await expect("after twenty quick changes of tabs")
    }

    /// Takes the whole display for some seconds, so it only runs when it is asked for: `make test-screen`.
    func fullScreen() async {
        await show("waves")
        for (name, isFull) in [("in full screen", true), ("after full screen", false)] {
            window.toggleFullScreen(nil)
            check(
                "the window is \(isFull ? "in" : "out of") full screen",
                await wait(8) { self.window.styleMask.contains(.fullScreen) == isFull })
            await pause(1.5)
            let result = await scroll()
            check("the page scrolls \(name)", result.isFine && !result.isShort && result.cover == nil, result.words)
        }
    }

    /// Reaches the internet, so it only runs when it is asked for by name: `--parts realscroll`.
    func realScroll() async {
        guard LaunchOptions.value(after: "--parts")?.contains("realscroll") == true else { return }
        let home = store.activeID
        for site in Self.knownSites {
            guard let url = URL(string: "https://\(site)") else { continue }
            let host = url.host() ?? site, meter = MainThreadMeter()
            meter.start()
            defer { meter.stop() }
            store.open(url, from: .keyboard)
            let tab = store.activeID, start = CACurrentMediaTime()
            _ = await wait(3) { self.page.isLoading }
            // As soon as there is anything to move, long before it is done.
            var early = Scrolled(isShort: true), slowest = 0.0
            while early.isShort, CACurrentMediaTime() - start < 10 {
                await pause(0.05)
                early = await scroll()
                slowest = max(slowest, early.answered)
            }
            let begun = CACurrentMediaTime() - start
            _ = await wait(6) { !self.page.isLoading }
            let loaded = await scroll()
            if let home { store.select(home, from: .pointer) }
            await pause(0.3)
            if let tab { store.select(tab, from: .pointer) }
            let back = await scroll()
            for result in [loaded, back] { slowest = max(slowest, result.answered) }
            let stands = meter.blocks.map(\.seconds).filter { $0 > 0.1 }
            check(
                "\(host) scrolls", [early, loaded, back].allSatisfy(\.isFine),
                String(format: "first try after %.1f s: ", begun)
                    + "\(early.words); loaded: \(loaded.words); after a change of tabs: \(back.words); "
                    + String(format: "slowest answer %.0f ms; ", slowest * 1000)
                    + "Nua stood still over 100 ms \(stands.count) times, longest "
                    + String(format: "%.0f ms", (meter.blocks.map(\.seconds).max() ?? 0) * 1000))
            if let tab { store.close(tab, from: .keyboard) }
        }
    }

    /// Sites that lock the page below a question about cookies, a sign-up or a wall for ads, and large ones from Indonesia.
    private static let lockingSites =
        knownSites + [
            "www.bild.de", "www.zeit.de", "www.lemonde.fr", "www.corriere.it", "elpais.com", "www.telegraph.co.uk",
            "www.independent.co.uk", "www.forbes.com", "www.businessinsider.com", "www.wired.com", "medium.com/tag/ocean",
            "www.quora.com/topic/Oceanography", "www.pinterest.com/ideas/", "www.linkedin.com", "www.tribunnews.com",
            "www.liputan6.com", "kumparan.com", "www.cnbcindonesia.com", "www.sindonews.com", "www.okezone.com",
            "www.idntimes.com", "www.suara.com", "www.shopee.co.id", "www.traveloka.com", "www.fandom.com", "www.dailymail.co.uk",
            "www.speedtest.net", "www.cnet.com",
        ]

    /// Whether blocking leaves a page locked without the box it was locked for: `--parts reallocks`. On the internet.
    func realLocks() async {
        guard LaunchOptions.value(after: "--parts")?.contains("reallocks") == true else { return }
        let half = LaunchOptions.value(after: "--half") ?? "", all = Self.lockingSites
        let sites = half == "1" ? Array(all[..<(all.count / 2)]) : half == "2" ? Array(all[(all.count / 2)...]) : all
        func look(_ blocks: Bool) async -> [String: [String]] {
            store.space.blocking.set(blocks)
            await pause(0.5)
            var found: [String: [String]] = [:]
            for start in stride(from: 0, to: sites.count, by: 6) {
                let some = sites[start..<min(start + 6, sites.count)]
                var tabs: [(String, TabID)] = []
                for site in some {
                    store.open(URL(string: "https://\(site)")!, from: .keyboard)
                    if let tab = store.activeID { tabs.append((site, tab)) }
                    await pause(0.6)
                }
                _ = await wait(6) { tabs.allSatisfy { self.store.models[$0.1]?.page?.isLoading == false } }
                for (_, tab) in tabs {
                    store.select(tab, from: .keyboard)
                    await pause(1.2)
                }
                for (site, tab) in tabs {
                    if let page = store.models[tab]?.page {
                        found[site] = await say(Self.lock, page).components(separatedBy: "|")
                    }
                    store.close(tab, from: .keyboard)
                }
            }
            return found
        }
        let with = await look(true), without = await look(false)
        store.space.blocking.set(true)
        for site in sites {
            let on = with[site] ?? [], off = without[site] ?? []
            // Locked, and nothing to be seen that it is locked for.
            let isStuck = on.count > 2 && on[0] == "locked" && on[1] == "no box"
            let isOurs = isStuck && !(off.count > 2 && off[0] == "locked" && off[1] == "no box")
            check(
                "\(site) is not left locked", !isOurs,
                "blocking: \(on.joined(separator: ", ")); without: \(off.joined(separator: ", "))")
        }
    }

    fileprivate static let lock = """
        const root = document.documentElement, body = document.body;
        if (!body) return 'empty|no box|0';
        const css = [getComputedStyle(root), getComputedStyle(body)];
        const tall = Math.max(root.scrollHeight, body.scrollHeight) > innerHeight + 40;
        const locked = css.some(s => /hidden|clip/.test(s.overflowY)) || css[1].position === 'fixed';
        const seen = [];
        for (const [x, y] of [[.5, .5], [.5, .9], [.5, .1], [.15, .5], [.85, .5]]) {
          let e = document.elementFromPoint(innerWidth * x, innerHeight * y), top = null;
          for (; e && e !== body && e !== root; e = e.parentElement) if (/fixed|sticky/.test(getComputedStyle(e).position)) top = e;
          if (top) seen.push(top);
        }
        const box = seen.some(e => e.innerText && e.innerText.trim().length > 20 || e.querySelector('iframe,img,input'));
        const cover = seen.find(e => { const r = e.getBoundingClientRect(); return r.width > innerWidth * .9 && r.height > innerHeight * .9; });
        const inner = [...document.querySelectorAll('main, div, section')].slice(0, 400)
          .some(e => e.clientHeight > innerHeight * .6 && e.scrollHeight > e.clientHeight + 100 && /auto|scroll/.test(getComputedStyle(e).overflowY));
        return [locked && tall && !inner ? 'locked' : tall || inner ? 'scrolls' : 'short', box || cover && !tall ? 'box' : 'no box',
          cover ? 'covered by ' + cover.tagName + '.' + String(cover.className).slice(0, 40) : 'open'].join('|')
        """
}
