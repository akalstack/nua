import Foundation
import SelancarCore
import SelancarEngine

/// Keeps the copy of the bookmarks that extensions see like ours. Ours is the one that counts: when the two differ, the
/// engine gets ours again. Only what an extension does goes the other way.
final class BookmarkMirror {
    /// More pages than this at once, and the person is told and can take it back.
    static let many = 5
    /// What comes within this time belongs together.
    private static let pause = 5.0

    private let shelf: BookmarkShelf
    private let engine: any BookmarkEngine
    /// How the bookmarks were before an extension could change them for the first time. That it is there says that both
    /// have met before.
    private let backup: URL?
    /// Many were changed by an extension. Comes again while more of them do.
    var changedMany: (Int, _ undo: @escaping () -> Void) -> Void = { _, _ in }

    private var isConnected = false
    private var early: [Data] = []
    private var isSending = false
    /// The changes of an extension that belong together, and what was there before them.
    private var burst: (before: Bookmarks, after: Bookmarks, count: Int, last: Date)?

    init(_ shelf: BookmarkShelf, _ engine: any BookmarkEngine, folder: URL?) {
        (self.shelf, self.engine) = (shelf, engine)
        backup = folder?.appending(path: "bookmarks-before-extensions.json")
        engine.bookmarkNews = { [weak self] in self?.take($0) }
        shelf.didChange.listen(self) { [unowned self] in send() }
        Task { [weak self] in await self?.connect() }
    }

    private func connect() async {
        await shelf.loaded()
        if let backup, !FileManager.default.fileExists(atPath: backup.path(percentEncoded: false)) {
            // Without a copy nothing may change them, so the next start tries again.
            guard await Self.write(shelf.bookmarks, to: backup) else { return }
            // An extension may have put some there before both were connected.
            if let data = await engine.bookmarksInEngine(), let found = Bookmarks(fromEngine: data), !found.isEmpty {
                shelf.change { _ = $0.merge(found.items) }
            }
            early = []
        }
        isConnected = true
        for news in early { take(news) }
        early = []
        send()
    }

    @concurrent private static func write(_ bookmarks: Bookmarks, to file: URL) async -> Bool {
        guard let data = try? JSONEncoder().encode(bookmarks) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    /// Several changes go together.
    private func send() {
        guard isConnected, !isSending else { return }
        isSending = true
        Task { [weak self] in
            guard let self else { return }
            isSending = false
            engine.setBookmarks(shelf.bookmarks.forEngine)
        }
    }

    private func take(_ data: Data) {
        guard isConnected else { return early.append(data) }
        // The engine waits for an answer, whatever became of this.
        defer { send() }
        guard let news = BookmarkNews.all(data) else { return }
        let before = shelf.bookmarks
        var after = before
        let count = after.apply(news)
        guard after != before else { return }
        shelf.change { $0.apply(news) }
        let isSame = burst.map { $0.after == before && Date.now.timeIntervalSince($0.last) < Self.pause } ?? false
        let all = (isSame ? burst?.count ?? 0 : 0) + count
        burst = (isSame ? burst?.before ?? before : before, after, all, .now)
        if all >= Self.many { changedMany(all) { [weak self] in self?.undo() } }
    }

    private func undo() {
        guard let burst else { return }
        self.burst = nil
        shelf.change {
            // The person did something since then. That stays, and only what is missing comes back.
            if $0 == burst.after { $0 = burst.before } else { _ = $0.merge(burst.before.items) }
        }
    }
}
