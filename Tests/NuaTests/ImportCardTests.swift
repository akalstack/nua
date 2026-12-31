import AppKit
import NuaCore
import NuaEngine
import Testing

@testable import Nua

/// Importing and choosing a search engine over the page, and into the right profile.
extension AppTests {
    @Suite struct ImportCardTests {
        private let center = WindowCenter()

        /// "Personal" in view and "Work" behind it, and a made-up Chrome with "Home" and "Work".
        private func start(choosesEngine: Bool = true) async throws -> (window: BrowserWindow, personal: Profile, work: Profile) {
            Preferences.useScratch()
            center.motion.override(.reduced)
            AccessibilityTree.listen()
            try makeChrome()
            await center.start()
            let window = try #require(center.windows.first).window
            if choosesEngine { window.shell.space.search.choose(.duckDuckGo) }
            return (window, center.profiles.first, center.addProfile("Work"))
        }

        private func makeChrome() throws {
            let chrome = AppFolders.otherBrowsers.appending(path: "Application Support/Google/Chrome")
            // Another test can have left more there.
            try? FileManager.default.removeItem(at: chrome)
            for (folder, site) in [("Default", "home"), ("Profile 1", "office")] {
                let place = chrome.appending(path: folder)
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                try Data(
                    """
                    {"version": 1, "roots": {"bookmark_bar": {"type": "folder", "name": "Bar", "children": [
                      {"type": "url", "guid": "\(site)", "name": "\(site)", "url": "https://\(site).example/", "date_added": "1"}]}}}
                    """.utf8
                ).write(to: place.appending(path: "Bookmarks"))
            }
            try Data(
                #"{"profile": {"info_cache": {"Default": {"name": "Home"}, "Profile 1": {"name": "Work"}}, "last_used": "Default"}}"#
                    .utf8
            ).write(to: chrome.appending(path: "Local State"))
        }

        private let chrome = InstalledBrowser(source: .chrome, name: "Google Chrome", icon: NSImage())

        private func card(_ window: BrowserWindow, again: Bool = false) async throws -> BringModel {
            window.showImport(again: again, from: [chrome])
            let model = try #require(window.bringing)
            try await until("the names of Chrome's profiles", sees: { "\(model.profiles)" }) { model.profile != nil }
            return model
        }

        private func choose(_ name: String, in model: BringModel) throws {
            model.profile = try #require(model.profiles.first { $0.name == name })
        }

        private func bookmarks(_ profile: Profile) -> [String] {
            center.space(of: profile).library.bookmarks.pages.map(\.displayTitle)
        }

        private func bring(_ model: BringModel) async throws {
            model.brings = [.bookmarks]
            model.start()
            try await until("the import", sees: { "\(model.importer.state)" }) { model.hasImported }
        }

        private func close(_ window: BrowserWindow) {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }

        private func end() async {
            for window in Set(center.windows.map(\.window)) { close(window) }
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        // MARK: Where it goes

        @Test func `the same name is suggested, and only that profile changes`() async throws {
            let (window, personal, work) = try await start()
            let model = try await card(window)
            #expect(model.goal == .profile(personal.id) && model.note != nil, "Home goes into the one in view, and it says so")
            try choose("Work", in: model)
            #expect(model.goal == .profile(work.id) && model.note == nil && BringRows.button(model) == "Import to Work")
            let (before, tabs) = (bookmarks(personal), window.shell.store.tabs)
            try await bring(model)
            #expect(bookmarks(work).contains("office") && !bookmarks(work).contains("home"))
            #expect(bookmarks(personal) == before && window.shell.store.tabs == tabs, "the other profile is as it was")
            #expect(model.canGoOn && model.canOpenGoal)
            model.openGoal()
            #expect(center.front?.space.profile.id == work.id)
            await end()
        }

        @Test func `a chosen goal stays when the other side changes, and the next time begins with it`() async throws {
            let (window, personal, work) = try await start()
            let model = try await card(window)
            model.choose(.profile(work.id))
            try choose("Work", in: model)
            try choose("Home", in: model)
            #expect(model.goal == .profile(work.id))
            try await bring(model)
            #expect(bookmarks(work).contains("home") && !bookmarks(personal).contains("home"))
            close(window)
            let next = try await card(window)
            #expect(next.profile?.name == "Home" && next.goal == .profile(work.id))
            close(window)

            center.show(work.id, in: window, from: .keyboard)
            let again = try await card(window, again: true)
            #expect(again.profile?.name == "Home" && again.goal == .profile(work.id))
            await end()
        }

        @Test func `a new profile is made only when the import begins`() async throws {
            let (window, personal, _) = try await start()
            let model = try await card(window)
            model.choose(try #require(model.newGoal))
            #expect(model.goalName == "Home" && center.profiles.all.count == 2)
            close(window)
            #expect(center.profiles.all.count == 2, "closing the card makes none")
            let next = try await card(window)
            next.choose(try #require(next.newGoal))
            try await bring(next)
            let made = try #require(center.profiles.all.last)
            #expect(center.profiles.all.count == 3 && made.displayName == "Home" && bookmarks(made).contains("home"))
            #expect(!bookmarks(personal).contains("home"))
            await end()
        }

        @Test func `what follows Chrome goes on into the profile of the same name, until another is chosen`() async throws {
            let (_, personal, work) = try await start()
            let profiles = await Importer.profiles(of: .chrome)
            let home = try #require(profiles.first { $0.name == "Home" }),
                office = try #require(profiles.first { $0.name == "Work" })
            let follower = center.follower
            follower.follow(home, current: personal.id)
            #expect(follower.following?.target == personal.id)
            follower.follow(office, current: personal.id)
            #expect(follower.following?.target == work.id)
            try await until("the bookmarks of Chrome") { bookmarks(work).contains("office") }
            #expect(!bookmarks(personal).contains("office"))
            follower.follow(home, into: work.id, current: personal.id)
            #expect(follower.following?.target == work.id && follower.following?.isTargetChosen == true)
            follower.stop()
            await end()
        }

        // MARK: As high as what it shows

        private func browser(_ source: OtherBrowser, _ name: String? = nil) -> InstalledBrowser {
            InstalledBrowser(source: source, name: name ?? source.name, icon: NSImage())
        }

        private func list(in view: NSView?) -> NSScrollView? {
            (view as? NSScrollView) ?? view?.subviews.lazy.compactMap { list(in: $0) }.first
        }

        /// How much of the list can be seen, and how much cannot without scrolling.
        private func list(of window: BrowserWindow) -> (seen: CGFloat, hidden: CGFloat) {
            guard let list = list(in: window.attachedSheet?.contentView), let content = list.documentView else { return (0, 0) }
            return (list.contentView.bounds.height, content.frame.height - list.contentView.bounds.height)
        }

        /// Everything can be seen, once the card stands still.
        private func fits(_ window: BrowserWindow, _ what: Comment, at place: SourceLocation = #_sourceLocation) async throws {
            func isAtRest() -> Bool { (window.attachedSheet as? CardWindow)?.isAtRest == true }
            try await until(what, seconds: 6, sees: { "\(list(of: window)), \(window.attachedSheet?.frame ?? .zero)" }, at: place)
            {
                list(of: window).seen > 40 && abs(list(of: window).hidden) < 1 && isAtRest()
            }
            // What changed a moment ago is perhaps not laid out yet, and then it was still the height of before.
            await window.attachedSheet?.rest()
            #expect(abs(list(of: window).hidden) < 1 && isAtRest(), "\(what): \(list(of: window))", sourceLocation: place)
        }

        private func show(_ window: BrowserWindow, _ browsers: [InstalledBrowser]) throws -> BringModel {
            window.showImport(from: browsers)
            return try #require(window.bringing)
        }

        @Test func `all of From can be seen, and the card follows when another browser is chosen`() async throws {
            let (window, _, _) = try await start()
            let model = try show(window, [chrome, browser(.safari)])
            try await until("the names of Chrome's profiles") { model.profile != nil }
            try await fits(window, "Chrome with its profile and kinds")
            let sheet = try #require(window.attachedSheet)
            let tree = await AccessibilityTree.settled(try #require(sheet.contentView))
            for name in ["Google Chrome", "Safari"] {
                let row = try #require(tree.items.first { $0.role == "Button" && $0.name.hasPrefix(name) }, "\(tree)")
                #expect(sheet.frame.contains(row.frame), "\(name) at \(row.frame) in \(sheet.frame)")
            }
            let top = sheet.frame.maxY
            model.choose(try #require(model.browsers.last))
            try await until("Safari cannot be read here") { model.needsFile }
            try await fits(window, "Safari with the steps of an export")
            model.choose(try #require(model.browsers.first))
            try await until("Chrome again") { model.profile != nil }
            try await fits(window, "Chrome again")
            #expect(abs(sheet.frame.maxY - top) < 1, "the upper edge stays")
            await end()
        }

        @Test func `how it went is seen as a whole, and so is From after it`() async throws {
            let (window, _, _) = try await start()
            // One kind does not work.
            try Data("no history".utf8).write(
                to: AppFolders.otherBrowsers.appending(path: "Application Support/Google/Chrome/Default/History"))
            let model = try await card(window)
            model.start()
            try await until("the import", sees: { "\(model.importer.state)" }) { model.hasImported }
            #expect(model.importer.outcomes.count >= 3)
            try await fits(window, "how it went")
            model.tryAgain(.history)
            try await until("the second time") { !model.isWorking }
            try await fits(window, "after Try Again")
            model.another()
            try await fits(window, "From again")
            await end()
        }

        @Test func `with many browsers the card stays in its window, and the chosen one can be seen`() async throws {
            let (window, _, _) = try await start()
            window.setContentSize(window.contentMinSize)
            let many = [chrome] + OtherBrowser.all.filter { $0 != .chrome }.map { browser($0) }
            let model = try show(window, many)
            try await until("the names of Chrome's profiles") { model.profile != nil }
            let sheet = try #require(window.attachedSheet)
            try await until("a few rows, and more below", sees: { "\(list(of: window))" }) {
                list(of: window).seen > 100 && list(of: window).hidden > 100
            }
            #expect(sheet.frame.height < window.frame.height, "\(sheet.frame) in \(window.frame)")
            await sheet.rest()
            let start = try #require(list(in: sheet.contentView)).contentView.bounds.minY
            #expect(start < 1, "it begins with From, and not at \(start)")
            model.choose(many.last)
            try await until("the last one is where it can be seen") {
                (list(in: sheet.contentView)?.contentView.bounds.minY ?? 0) > 100
            }
            let low = sheet.frame.height
            window.setContentSize(CGSize(width: 1200, height: 900))
            try await until("the card grows with its window") { sheet.frame.height > low + 50 }
            await end()
        }

        @Test func `without another browser it says so`() async throws {
            let (window, _, _) = try await start()
            _ = try show(window, [])
            try await fits(window, "a line about it")
            let tree = await AccessibilityTree.settled(try #require(window.attachedSheet?.contentView))
            #expect(tree.description.contains("No other browser was found"), "\(tree)")
            await end()
        }

        @Test func `a long name moves nothing out of the card, and the buttons end where the list does`() async throws {
            let (window, _, _) = try await start()
            let long = center.addProfile(String(repeating: "A name without an end ", count: 6))
            let model = try await card(window)
            model.choose(.profile(long.id))
            func edges(_ last: String) async throws -> (left: CGFloat, right: CGFloat) {
                try await fits(window, "the card with \(last)")
                let sheet = try #require(window.attachedSheet)
                let tree = await AccessibilityTree.settled(try #require(sheet.contentView))
                for item in tree.controls {
                    #expect(
                        item.frame.minX >= sheet.frame.minX + 20 && item.frame.maxX <= sheet.frame.maxX - 20,
                        "“\(item.name)” at \(item.frame) in \(sheet.frame)")
                }
                let title = try #require(tree.items.first { $0.role == "Heading" || $0.role == "StaticText" }, "\(tree)")
                let button = try #require(tree.items.first { $0.role == "Button" && $0.name.hasPrefix(last) }, "\(tree)")
                return (title.frame.minX - sheet.frame.minX, sheet.frame.maxX - button.frame.maxX)
            }
            let before = try await edges("Import to")
            #expect(abs(before.left - 22) < 1.5 && abs(before.right - 22) < 1.5, "\(before)")
            try await bring(model)
            let after = try await edges("Done")
            #expect(abs(after.left - 22) < 1.5 && abs(after.right - 22) < 1.5, "\(after)")
            await end()
        }

        @Test func `the card grows in small steps, and with Reduce Motion at once`() async throws {
            let (window, _, _) = try await start()
            let model = try await card(window)
            try await fits(window, "at rest")
            let sheet = try #require(window.attachedSheet)
            final class Heights { var all: [CGFloat] = [] }
            let heights = Heights()
            let watcher = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: sheet, queue: nil
            ) { _ in MainActor.assumeIsolated { heights.all.append(sheet.frame.height) } }
            defer { NotificationCenter.default.removeObserver(watcher) }
            model.brings = [.bookmarks]
            model.start()
            try await until("the import") { model.hasImported }
            try await fits(window, "how it went")
            // It starts, it ends, and the lines in between.
            #expect(heights.all.count <= 4, "\(heights.all)")
            heights.all = []
            center.motion.override(.full)
            model.another()
            try await until("it begins to grow") { !heights.all.isEmpty }
            try await fits(window, "From again")
            #expect(heights.all.count > 4, "\(heights.all)")
            for (before, after) in zip(heights.all, heights.all.dropFirst()) {
                #expect(after > before - 6, "it only grows: \(heights.all)")
            }
            await end()
        }

        @Test func `the card for a search engine shows its list too`() async throws {
            let (window, _, _) = try await start(choosesEngine: false)
            if window.attachedSheet == nil { window.showSearchEngines() }
            try await until("the engines", sees: { "\(list(of: window))" }) { list(of: window).seen > 200 }
            close(window)
            await end()
        }

        @Test func `what is wrong with a page is seen as a whole`() async throws {
            let (window, _, _) = try await start()
            window.shell.store.open(try #require(URL(string: "https://a.example/")), from: .keyboard)
            await window.rest()
            let page = try #require(window.shell.store.activePage)
            page.pretend(.couldNotLoad(try #require(URL(string: "https://a.example/")), reason: "The server does not answer"))
            window.shell.showPageProblems()
            try await until("the sheet") { window.attachedSheet != nil }
            try await until("the problem", seconds: 6, sees: { "\(list(of: window)), \(window.attachedSheet?.frame ?? .zero)" }) {
                list(of: window).seen > 30 && abs(list(of: window).hidden) < 1
            }
            close(window)
            await end()
        }

        // MARK: In setup

        /// Skip stands beside the longest button of setup, "Import to" with the name of a profile.
        @Test(arguments: ["en", "id"], ["", "A name of a profile without an end"])
        func `Skip keeps its word in one line beside a long button`(language: String, name: String) async throws {
            let before = Language.current
            defer { Language.current = before }
            if language != "en" {
                let file = sourceFile().appending(path: "../../../Languages/\(language).json").standardized
                Language.current = try Language(code: language, file: Data(contentsOf: file))
            }
            let (window, _, _) = try await start()
            window.setContentSize(window.contentMinSize)
            window.showSetup()
            let setup = try #require(window.setup)
            for _ in 0..<12 where setup.step != .bring { setup.skip() }
            // Without a browser on this Mac there is nothing to import from.
            try #require(setup.step == .bring)
            try await until("whether the browser can be read") { setup.bring.profile != nil || setup.bring.needsFile }
            if let chrome = setup.bring.browsers.first(where: { $0.source == .chrome }) {
                setup.bring.choose(chrome)
                try await until("the names of Chrome's profiles") { setup.bring.profile != nil }
            }
            if !name.isEmpty { setup.bring.choose(.profile(center.addProfile(name).id)) }
            await window.rest()
            let tree = await AccessibilityTree.settled(try #require(window.contentView))
            let word = say("Skip"), font = NSFont.systemFont(ofSize: 13, weight: .medium)
            let skip = try #require(tree.items.first { $0.role == "Button" && $0.name == word }, "\(tree.description)")
            let wide = (word as NSString).size(withAttributes: [.font: font]).width
            #expect(skip.frame.width >= wide + 20, "\(skip.frame.width) for a word of \(wide)")
            let main = try #require(
                tree.items.last {
                    $0.role == "Button" && $0.frame.minX > skip.frame.maxX && abs($0.frame.midY - skip.frame.midY) < 2
                })
            let back = try #require(tree.items.first { $0.role == "Button" && $0.name == say("Back") })
            // The sheet of a small window is 376 wide and begins at 6, with 22 around its words.
            let right = window.frame.minX + 6 + 376 - 22
            #expect(main.frame.maxX < right + 1 && back.frame.maxX < skip.frame.minX, "\(back.frame) \(skip.frame) \(main.frame)")
            setup.finish()
            await end()
        }

        // MARK: Nothing came

        @Test func `what was not there is neither a success nor an error`() async throws {
            let (window, _, _) = try await start()
            let model = try await card(window)
            try await bring(model)
            #expect(BringRows.title(model) == "Your things are here")
            try await fits(window, "the first time")
            #expect(try await hasCheck(window))
            close(window)
            // Everything is here already.
            let next = try await card(window)
            next.brings = [.bookmarks, .history]
            next.start()
            try await until("the import") { next.hasImported }
            #expect(
                next.importer.outcomes.map(\.outcome) == [
                    .nothing("You already had the bookmarks"), .nothing("No history there"),
                ])
            #expect(BringRows.title(next) == "Nothing new came over")
            try await fits(window, "the second time")
            #expect(try await !hasCheck(window))
            let tree = await AccessibilityTree.settled(try #require(window.attachedSheet?.contentView))
            #expect(tree.description.contains("No history there"), "\(tree)")
            await end()
        }

        /// Whether something at the left edge, where the marks stand, has the accent color.
        private func hasCheck(_ window: BrowserWindow) async throws -> Bool {
            let sheet = try #require(window.attachedSheet)
            await window.rest()
            let picture = try #require(Camera.picture(of: sheet.windowNumber))
            let scale = CGFloat(picture.width) / sheet.frame.width, bitmap = NSBitmapImageRep(cgImage: picture)
            for x in stride(from: Int(24 * scale), to: Int(60 * scale), by: 1) {
                for y in stride(from: Int(70 * scale), to: picture.height - Int(70 * scale), by: 1) {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if color.alphaComponent > 0.9, color.blueComponent - color.redComponent > 0.4 { return true }
                }
            }
            return false
        }

        // MARK: Over the page

        @Test func `the import is a card over the page, and Escape leaves everything as it was`() async throws {
            let (window, _, _) = try await start()
            let tabs = window.shell.store.tabs
            _ = try await card(window)
            let sheet = try #require(window.attachedSheet)
            #expect(window.setup == nil && !window.shell.isInSetup)
            #expect(sheet.frame.width < 600 && sheet.frame.height > 200, "\(sheet.frame)")
            let escape = AIOffTests.press("\u{1b}", [])
            #expect(sheet.performKeyEquivalent(with: escape))
            try await until("the card is gone") { window.attachedSheet == nil }
            #expect(window.bringing == nil && window.shell.store.tabs == tabs)
            await end()
        }

        @Test func `an import goes on without its card, tells how it went, and can be looked at again`() async throws {
            let (window, _, _) = try await start()
            let model = try await card(window)
            model.brings = [.bookmarks]
            model.start()
            close(window)
            try await until("the note", sees: { "\(model.importer.state)" }) {
                center.front?.notice?.text == "The import to Personal is done"
            }
            // The app does it with every window.
            window.shell.openImport = { [weak window] in window?.showImport(again: $0) }
            center.front?.notice?.action?.run()
            #expect(window.attachedSheet != nil && window.bringing === model && model.hasImported)
            model.another()
            #expect(model.profile?.name == "Work" && !model.hasImported, "the next profile of the same browser")
            await end()
        }

        @Test func `the missing search engine is asked for in a card, and can wait`() async throws {
            let (window, _, _) = try await start(choosesEngine: false)
            let shell = window.shell
            if window.attachedSheet == nil { window.showSearchEngines() }
            #expect(window.attachedSheet != nil && window.setup == nil && !shell.space.search.isChosen)
            close(window)
            guard case .search(_, let address)? = shell.destinations(for: "tide table").first else {
                Issue.record("no search")
                return
            }
            #expect(address.host() == "duckduckgo.com" && !shell.space.search.isChosen, "nobody chose for them")
            await end()
        }
    }
}
