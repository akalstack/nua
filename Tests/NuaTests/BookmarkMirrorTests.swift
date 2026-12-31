import Foundation
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Has bookmarks as Chromium does, and can change them as an extension would.
private final class MarkedEngine: BrowserEngine, BookmarkEngine {
    var bookmarks: (any BookmarkEngine)? { self }
    var bookmarkNews: (Data) -> Void = { _ in }
    var own = Bookmarks()
    /// Every list it was given.
    var given: [Bookmarks] = []
    func bookmarksInEngine() async -> Data? { own.forEngine }
    func setBookmarks(_ all: Data) { if let list = Bookmarks(fromEngine: all) { given.append(list) } }

    func tell(_ news: String) { bookmarkNews(Data(news.utf8)) }
    func remove(_ all: [Bookmark]) {
        tell("[" + all.map { #"{"kind":"removed","id":"\#($0.id.text)","count":1}"# }.joined(separator: ",") + "]")
    }

    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

extension AppTests {
    @Suite struct BookmarkMirrorTests {
        private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        private func mark(_ name: String) -> Bookmark { Bookmark(name, url: URL(string: "https://\(name).example/")!) }

        /// Times lose a tiny part of a second on the way.
        private func ids(_ marks: Bookmarks) -> [Bookmark.ID] { marks.items.map(\.id) + marks.pages.map(\.id) }

        private func space(_ engine: MarkedEngine) -> Space {
            Space(profile: ProfileList().first, isPrivate: false, engine: engine, folder: folder)
        }
        private func save(_ marks: Bookmarks) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(marks).write(to: folder.appending(path: "bookmarks.json"))
        }

        @Test func `the first time both lists come together, with a copy of ours from before`() async throws {
            defer { try? FileManager.default.removeItem(at: folder) }
            let ours = Bookmarks([mark("tide"), Bookmark(folder: "Boards", [mark("long")])])
            try save(ours)
            let engine = MarkedEngine()
            engine.own = Bookmarks([mark("tide"), mark("reef")])
            let space = space(engine)
            try await until("the engine to have them") { !engine.given.isEmpty }
            #expect(space.library.bookmarks.pages.map(\.title) == ["tide", "long", "reef"], "none is there twice")
            #expect(ids(try #require(engine.given.last)) == ids(space.library.bookmarks))
            let copy = try Data(contentsOf: folder.appending(path: "bookmarks-before-extensions.json"))
            #expect(try JSONDecoder().decode(Bookmarks.self, from: copy) == ours)
        }

        @Test func `at the next start ours is the one that counts`() async throws {
            defer { try? FileManager.default.removeItem(at: folder) }
            let ours = Bookmarks([mark("tide")])
            try save(ours)
            try Data("[]".utf8).write(to: folder.appending(path: "bookmarks-before-extensions.json"))
            let engine = MarkedEngine()
            engine.own = Bookmarks([mark("gone")])
            let space = space(engine)
            try await until("the engine to have them") { !engine.given.isEmpty }
            #expect(space.library.bookmarks == ours && engine.given.map(ids) == [ids(ours)])
        }

        @Test func `what an extension does is done in ours, and answered`() async throws {
            let engine = MarkedEngine()
            let space = Space.temporary(engine: engine)
            try await until("the start") { !engine.given.isEmpty }
            let before = engine.given.count
            engine.tell(
                #"[{"kind":"added","id":"\#(Bookmark.ID().text)","title":"Reef","added":5,"url":"https://reef.example/","parent":""}]"#
            )
            #expect(space.library.bookmarks.items.map(\.title) == ["Reef"])
            #expect(space.extensions.news == nil, "one is nothing to tell about")
            try await until("the answer") { engine.given.count > before }
            engine.tell("not a list")
            try await until("an answer to what cannot be read") { engine.given.count > before + 1 }
            #expect(ids(try #require(engine.given.last)) == ids(space.library.bookmarks))
        }

        @Test func `an extension that takes many away can be undone, and what the person did since stays`() async throws {
            let engine = MarkedEngine()
            let space = Space.temporary(engine: engine)
            let shelf = space.library.shelf, all = (1...8).map { mark("bay\($0)") }
            shelf.change { $0.insert(all) }
            try await until("the start") { engine.given.last?.items.count == 8 }
            func undo() throws -> (count: Int, run: () -> Void) {
                guard case .changedBookmarks(let count, let undo)? = space.extensions.news else {
                    throw Missing()
                }
                return (count, undo)
            }
            engine.remove(Array(all[0..<4]))
            #expect(space.extensions.news == nil)
            engine.remove(Array(all[4..<8]))
            #expect(shelf.bookmarks.isEmpty)
            let first = try undo()
            #expect(first.count == 8, "they belong together")
            first.run()
            #expect(shelf.bookmarks.items == all)
            engine.remove(all)
            shelf.change { $0.insert([mark("new")]) }
            try undo().run()
            #expect(shelf.bookmarks.pages.map(\.title) == ["new"] + all.map(\.title))
        }
        private struct Missing: Error {}

        @Test func `a private window has no copy of its own`() async throws {
            let engine = MarkedEngine()
            _ = Space(profile: ProfileList().first, isPrivate: true, engine: engine, folder: nil)
            try await Task.sleep(for: .milliseconds(50))
            #expect(engine.given.isEmpty)
        }
    }
}
