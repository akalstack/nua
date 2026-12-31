import SelancarCore
import SelancarEngine
import SwiftUI

/// Pages that Chromium stops, with made-up sites on this Mac and no list of Google.
extension EngineCheck {
    func warnings() async {
        guard let choices = store.space.engine.choices else { return }
        func address(_ host: String, _ path: String) -> URL {
            var address = URLComponents(url: pages.appending(path: path), resolvingAgainstBaseURL: false)!
            address.host = host
            return address.url!
        }
        var warning: PageWarning? { page.failure?.warning }
        func meet(_ url: URL, _ kind: PageWarning.Kind, _ name: String) async {
            page.engine.load(url)
            check("\(name) is stopped", await wait { warning?.kind == kind }, "\(page.failure.map { "\($0)" } ?? page.title)")
        }

        for (host, kind) in [("trap.example", PageWarning.Kind.phishing), ("harm.example", .harmful)] {
            await meet(address(host, "page/1"), kind, host)
            let said = try? await (page.engine as? any PageActions)?.run("return 'yes'", [:])
            check("no script reaches the warning", said == nil, said ?? "")
        }
        await show("page/2")
        check("another page takes the warning away", page.failure == nil && page.title == "Reef map", page.title)

        choices.setSecureFirst(.always)
        await meet(address("plain.example", "page/2"), .notEncrypted, "a site without encryption")
        page.engine.openAnyway()
        check(
            "the person can open it anyway", await wait { self.page.failure == nil && self.page.title == "Reef map" }, page.title)
        choices.setSecureFirst(PageChoices.secureFirst)

        guard let locked = LaunchOptions.value(after: "--locked").flatMap(URL.init) else {
            return skip("a certificate that nobody vouches for", "no --locked")
        }
        await meet(locked, .notPrivate, "a certificate that nobody vouches for")
        page.engine.reload()
        _ = await wait(2) { self.page.isLoading }
        check("trying again changes nothing", await wait { warning?.kind == .notPrivate && !self.page.isLoading }, page.title)
        page.engine.openAnyway()
        check(
            "the person can go past it", await wait { self.page.failure == nil && self.page.title == "Locked reef" }, page.title)
        await show("page/1")
        await backToSafetyInTab(locked)
        await backToSafety(locked)
    }

    /// With no page before the warning, Chromium's button leads to Chromium's new tab page. In a tab of Nua that ended the
    /// app, and now the tab is a new one of Nua's. Nua's own view lies over the warning there, so a script presses the button.
    private func backToSafetyInTab(_ locked: URL) async {
        guard let folder = LaunchOptions.value(after: "--user-data-dir") else {
            return skip("Back to safety in a tab", "no --user-data-dir")
        }
        var address = URLComponents(url: locked, resolvingAgainstBaseURL: false)!
        address.host = "dune.example"
        let before = store.activeID
        store.open(address.url!, from: .keyboard)
        _ = await wait(15) { self.page.failure?.warning != nil && !self.page.isLoading }
        let tab = store.activeID
        guard let line = await ToolsLine(folder: URL(filePath: folder), page: address.url!.absoluteString) else {
            return check("the warning in a tab can be reached", false, page.title)
        }
        _ = await line.value("setTimeout(() => document.getElementById('primary-button').click()); ''", asPerson: true)
        line.close()
        check(
            "Back to safety in a tab leads to Nua's new tab", await wait(15) { self.isNewTab(tab) }, store.activePage?.title ?? ""
        )
        // Chromium's page asked for its parts a moment after it showed, and that was the end of the app.
        await pause(3)
        for address in ["chrome://newtab/", "chrome://new-tab-page/"] {
            store.open(URL(string: address)!, from: .keyboard)
            let made = store.activeID
            check("\(address) as typed is Nua's new tab", await wait(15) { self.isNewTab(made) }, store.activePage?.title ?? "")
            await pause(3)
            if let made, made != tab { shell.closeTabs([made], from: .keyboard) }
        }
        if let tab, tab != before { shell.closeTabs([tab], from: .keyboard) }
        if let before { store.activatePane(before) }
        await otherWaysToChromiumsNewTab(folder)
        await show("page/1")
    }

    private func isNewTab(_ id: TabID?, in other: BrowserStore? = nil) -> Bool {
        let store = other ?? store
        guard let id, store.activeID == id else { return false }
        return store.activePage == nil && store.tabs.tabs.first { $0.id == id }?.url == nil
    }

    /// A tab that woke, one with history, a private window and an extension.
    private func otherWaysToChromiumsNewTab(_ folder: String) async {
        let address = URL(string: "chrome://newtab/")!
        await show("page/1")
        let empty = store.openNewTab(from: .keyboard)
        store.load(address, in: empty)
        check("a restored tab at that address is Nua's new tab", await wait(15) { self.isNewTab(empty) })
        await pause(2)
        shell.closeTabs([empty], from: .keyboard)

        store.open(pages.appending(path: "page/2"), from: .keyboard)
        _ = await wait { self.page.title == "Reef map" }
        let second = store.activeID
        page.engine.load(address)
        check("a page that goes there is Nua's new tab", await wait(15) { self.isNewTab(second) })
        await pause(2)
        if let second { shell.closeTabs([second], from: .keyboard) }
        if let other = shell.windows?.openPrivate(from: shell.space) {
            other.shell.store.open(address, from: .keyboard)
            let made = other.shell.store.activeID
            check("in a private window it is Nua's new tab", await wait(15) { self.isNewTab(made, in: other.shell.store) })
            await pause(2)
            other.window.close()
            window.makeKeyAndOrderFront(nil)
        }

        await chromiumsNewTabThatStays(address)
        await show("page/1")
        guard let path = LaunchOptions.value(after: "--tab-extension"), let engine = store.space.engine.extensions else {
            return skip("an extension opens a tab", "no --tab-extension")
        }
        let known = Set(shell.extensions.buttons.map(\.id))
        _ = await engine.loadExtension(at: URL(filePath: path))
        await pause(2)
        if let line = await ToolsLine(folder: URL(filePath: folder), page: "/background.js") {
            let tabs = Set(store.tabs.tabs.map(\.id))
            _ = await line.value("chrome.tabs.create({}); ''")
            line.close()
            _ = await wait(15) { self.store.tabs.tabs.contains { !tabs.contains($0.id) } }
            let made = store.tabs.tabs.map(\.id).first { !tabs.contains($0) }
            check(
                "a tab an extension opens is Nua's new tab", await wait(15) { self.isNewTab(made) }, store.activePage?.title ?? ""
            )
            await pause(2)
            if let made { shell.closeTabs([made], from: .keyboard) }
        } else {
            check("an extension opens a tab", false, "its script cannot be reached")
        }
        _ = await wait { self.shell.extensions.buttons.contains { !known.contains($0.id) } }
        for button in shell.extensions.buttons where !known.contains(button.id) { engine.removeExtension(button.id) }
        await show("page/1")
    }

    /// A pinned tab, one that an AI works in and a look at a link keep their page. Chromium's is seen there, and must not end
    /// the app.
    private func chromiumsNewTabThatStays(_ address: URL) async {
        let isNeeded = store.needsPage
        defer { store.needsPage = isNeeded }
        for name in ["a pinned tab", "a tab an AI works in", "a look at a link"] {
            await show("page/1")
            let home = store.activeID, isLook = name.hasSuffix("link")
            if isLook {
                _ = store.peekAt(pages.appending(path: "page/2"), from: page.engine)
            } else {
                store.open(pages.appending(path: "page/2"), from: .keyboard)
            }
            func seen() -> PageModel? { isLook ? shell.peekPage : store.activePage }
            guard await wait(until: { seen()?.title == "Reef map" }), let there = seen() else {
                check("\(name) opens", false)
                continue
            }
            let id = store.activeID
            if name.contains("pinned"), let id { store.setPinned(true, [id], from: .keyboard) }
            if name.contains("AI") { store.needsPage = { $0 == id || isNeeded($0) } }
            there.engine.load(address)
            let arrived = await wait(15) { there.url?.isEngineNewTab == true && !there.isLoading }
            // Its parts come a moment after it.
            await pause(3)
            check("Chromium's new tab page stands in \(name)", arrived && seen() === there, there.url?.absoluteString ?? "none")
            there.engine.load(pages.appending(path: "page/3"))
            check("and another page follows it in \(name)", await wait { there.title == "Wind forecast" }, there.title)
            if isLook {
                shell.closePeek(from: .keyboard, always: true)
            } else if let id, id != home {
                if name.contains("pinned") { store.setPinned(false, [id], from: .keyboard) }
                shell.closeTabs([id], from: .keyboard)
            }
            store.needsPage = isNeeded
            await pause(0.3)
        }
    }

    /// Chromium draws its own windows for pop-ups, and there its warning page and its buttons are what the person sees.
    private func backToSafety(_ locked: URL) async {
        guard let folder = LaunchOptions.value(after: "--user-data-dir") else {
            return skip("Back to safety", "no --user-data-dir")
        }
        // Gone past once, a site is not warned of again. So each try has one of its own.
        func unsafe(_ host: String) -> URL {
            var address = URLComponents(url: locked, resolvingAgainstBaseURL: false)!
            address.host = host
            return address.url!
        }
        let tries = [
            ("without a page before it", unsafe("cove.example"), unsafe("cove.example")),
            ("with a page before it", unsafe("bay.example"), pages.appending(path: "page/2")),
            ("in a private window without a page before it", unsafe("reef.example"), unsafe("reef.example")),
        ]
        for (name, unsafe, first) in tries {
            var known = Set(NSApp.windows.map(ObjectIdentifier.init))
            func popups() -> [NSWindow] {
                NSApp.windows.filter { $0.isVisible && $0.parent == nil && !known.contains(ObjectIdentifier($0)) }
            }
            await show("page/1")
            var opening = "/page/1"
            var other: WindowCenter.Open?
            if name.hasPrefix("in a private") {
                other = shell.windows?.openPrivate(from: shell.space)
                opening = "/page/3"
                other?.shell.store.open(pages.appending(path: "page/3"), from: .keyboard)
                _ = await wait { other?.shell.store.activePage?.title != "" && other?.shell.store.activePage?.isLoading == false }
                await other?.shell.store.activePage?.engine.didRenderCurrentSize()
            }
            defer {
                other?.window.close()
                window.makeKeyAndOrderFront(nil)
            }
            known = Set(NSApp.windows.map(ObjectIdentifier.init))
            let opener = await ToolsLine(folder: URL(filePath: folder), page: opening)
            _ = await opener?.value("open('\(first.absoluteString)', '', 'width=600,height=500'); ''", asPerson: true)
            opener?.close()
            guard await wait(until: { !popups().isEmpty }), let popup = popups().first else {
                check("a pop-up opens \(name)", false)
                continue
            }
            if first != unsafe {
                await pause(1)
                let before = await ToolsLine(folder: URL(filePath: folder), page: "/page/2")
                _ = await before?.value("location.href = '\(unsafe.absoluteString)'", asPerson: true)
                before?.close()
            }
            var found: (ToolsLine, String)?
            let began = CACurrentMediaTime()
            while found == nil, CACurrentMediaTime() - began < 30 {
                await pause(0.5)
                guard let line = await ToolsLine(folder: URL(filePath: folder), page: unsafe.absoluteString) else { continue }
                let place = await line.value(
                    "(() => { const b = document.getElementById('primary-button').getBoundingClientRect(); "
                        + "return b.width ? (b.x + b.width / 2) + ' ' + (innerHeight - b.y - b.height / 2) : '' })()")
                if let place, !place.isEmpty { found = (line, place) } else { line.close() }
            }
            guard let (line, place) = found else {
                check("the warning has its button in a pop-up \(name)", false, popup.title)
                popup.performClose(nil)
                continue
            }
            line.close()
            let parts = place.split(separator: " ").compactMap { Double($0) }
            popup.makeKeyAndOrderFront(nil)
            await pause(0.3)
            mouse(at: CGPoint(x: parts[0], y: parts[1]), in: popup)
            await pause(3)
            // Chromium's own new tab page, when there is nothing to go back to.
            let wanted = first == unsafe ? (other == nil ? "New Tab" : "New Incognito Tab") : "Reef map"
            _ = await wait { popup.title.hasPrefix(wanted) }
            check("Back to safety leads away \(name)", popup.isVisible && popup.title.hasPrefix(wanted), popup.title)
            popups().forEach { $0.performClose(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        await show("page/1")
    }

    /// Google's own pages for trying it, with the real list. Needs a build with SELANCAR_SAFE_BROWSING_KEY, and a new folder
    /// first loads the list, which can take minutes.
    func dangerousPages() async {
        guard LaunchOptions.value(after: "--parts")?.contains("dangerous") == true else { return }
        let start = CACurrentMediaTime()
        for (name, kind) in [("phishing", PageWarning.Kind.phishing), ("malware", .harmful), ("unwanted", .harmful)] {
            guard let url = URL(string: "https://testsafebrowsing.appspot.com/s/\(name).html") else { continue }
            var isStopped = false
            while !isStopped, CACurrentMediaTime() - start < 420 {
                page.engine.load(url)
                isStopped = await wait(6) {
                    // Not the warning of the page before.
                    guard case .stopped(let place, let warning) = self.page.failure else { return false }
                    return place == url && warning.kind == kind
                }
                if !isStopped { await pause(4) }
            }
            check(
                "Google's page for \(name) is stopped", isStopped,
                "\(page.failure.map { "\($0)" } ?? page.title), after \(Int(CACurrentMediaTime() - start)) s")
        }
        page.engine.load(URL(string: "https://example.com/")!)
        check(
            "an ordinary page opens", await wait(20) { self.page.failure == nil && self.page.title == "Example Domain" },
            page.title)
    }
}
