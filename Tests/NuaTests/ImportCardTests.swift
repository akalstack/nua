import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Importing and choosing a search engine over the page, and into the right profile.
extension AppTests {
    @Suite struct ImportCardTests {
        private let center = WindowCenter()

        /// "Personal" in view and "Work" behind it, and a made-up Chrome with "Home" and "Work".
        private func start(choosesEngine: Bool = true) async throws -> (window: BrowserWindow, personal: Profile, work: Profile) {
            Preferences.useScratch()
            center.motion.override(.reduced)
            try makeChrome()
            await center.start()
            let window = try #require(center.windows.first).window
            if choosesEngine { window.shell.space.search.choose(.duckDuckGo) }
            return (window, center.profiles.first, center.addProfile("Work"))
        }

        private func makeChrome() throws {
            let chrome = AppFolders.otherBrowsers.appending(path: "Application Support/Google/Chrome")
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
