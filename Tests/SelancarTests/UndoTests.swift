import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Small deletes happen at once, and the button and Command-Z bring back all of it.
extension AppTests {
    @Suite struct UndoTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let engine = KeepingEngine()
        private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        private var library: Library { shell.space.library }

        init() { (shell, window) = testWindow(engine: engine, folder: folder) }

        private func end() async {
            await shell.profile.end()
            try? FileManager.default.removeItem(at: folder)
        }

        private func pressUndo() -> Bool { window.performKeyEquivalent(with: AIOffTests.press("z", .command)) }

        private func history() async -> [HistoryEntry] { await library.history.pages(limit: 500) }

        private func addHistory() async -> [HistoryEntry] {
            _ = await library.add(
                (0..<6).map { index in
                    HistoryEntry(
                        url: URL(string: "https://\(index < 4 ? "tides" : "boats").example/secretword\(index)")!,
                        title: "Page \(index)", visits: index + 1,
                        last: Date(timeIntervalSince1970: 1_800_000_000 - Double(index)))
                })
            return await history()
        }

        @Test func `history is gone everywhere at once, and Undo brings back one, several and a site as they were`() async throws
        {
            let all = await addHistory()
            for gone in [[all[1]], Array(all[2...4])] {
                shell.deleteFromHistory(gone.map(\.url))
                try await until("they are gone") { await history().count == all.count - gone.count }
                try await until("no suggestion either") {
                    !library.recent.contains { page in gone.contains { $0.url == page.url } }
                }
                try await until("the engine forgets them") { engine.deleted.last == .pages(gone.map(\.url)) }
                // Not in any file, as long as Undo could bring it back.
                for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
                    guard let bytes = try? Data(contentsOf: folder.appending(path: name)) else { continue }
                    for one in gone { #expect(bytes.range(of: Data(one.url.lastPathComponent.utf8)) == nil, "in \(name)") }
                }
                #expect(pressUndo())
                try await until("they are back") { await history() == all }
                try await until("the engine has them too") { engine.putBack.last?.map(\.url) == gone.map(\.url) }
            }
            shell.deleteFromHistory(site: "tides.example")
            try await until("the site is gone") { await history().count == 2 }
            #expect(shell.undoRemoval())
            try await until("the site is back") { await history() == all && library.recent.count == all.count }
            await end()
        }

        @Test func `without an Undo it is gone for good`() async throws {
            let all = await addHistory()
            shell.deleteFromHistory([all[0].url])
            try await until("it is gone") { await history().count == 5 }
            shell.deleteFromHistory([all[1].url])
            try await until("the next one too") { await history().count == 4 }
            #expect(pressUndo())
            try await until("only the last is back") { await history() == Array(all.dropFirst()) }
            shell.closeNotice()
            #expect(!pressUndo() || shell.notice == nil)
            await end()
        }

        @Test func `bookmarks are back in their folder and order`() async throws {
            let shelf = library.shelf
            shelf.change {
                $0.insert([
                    Bookmark("Harbour", url: URL(string: "https://harbour.example/")!),
                    Bookmark(folder: "Boats", ["One", "Two"].map { Bookmark($0, url: URL(string: "https://\($0).example/")!) }),
                    Bookmark("Tides", url: URL(string: "https://tides.example/")!),
                ])
            }
            let old = shelf.bookmarks
            shell.removeBookmarks(Set(old.items.prefix(2).map(\.id)))
            #expect(shelf.bookmarks.items.count == 1)
            #expect(pressUndo() && shelf.bookmarks == old)
            await end()
        }

        @Test func `the key is for the words while somebody types`() async throws {
            var isBack = false
            let field = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
            field.allowsUndo = true
            window.contentView?.addSubview(field)
            #expect(window.makeFirstResponder(field))
            shell.offerUndo("Removed", undo: { isBack = true })
            field.insertText("words", replacementRange: NSRange(location: 0, length: 0))
            #expect(!shell.undoByKey(at: field) && !isBack)
            field.undoManager?.removeAllActions()
            #expect(shell.undoByKey(at: field) && isBack, "nothing was typed there")
            await end()
        }

        @Test func `a list of Settings gets back what was taken out`() async throws {
            let sites = shell.space.sites
            for site in ["a.example", "b.example", "c.example"] { sites.change { $0.keepAwake(site) } }
            let old = sites.rules
            // What the button of the list does.
            sites.change { $0.allowSleep("b.example") }
            shell.offerUndo("Removed b.example", undo: { sites.change { $0.keepAwake("b.example") } })
            #expect(sites.rules != old)
            #expect(pressUndo() && sites.rules == old)
            await end()
        }

        @Test func `what was still leaving when Selancar ended is deleted at the next start`() {
            var leaving = Leaving("test.leaving")
            leaving.insert("one")
            leaving.insert("two")
            leaving.remove("two")
            var next = Leaving("test.leaving")
            #expect(next.ids == ["one"] && next.takeLeft() == ["one"] && next.takeLeft().isEmpty)
            next.remove("one")
            #expect(Leaving("test.leaving").ids.isEmpty)
        }
    }
}
