import Foundation

/// How an engine is told all bookmarks, and tells its own. The ids are the same on both sides.
private struct EngineBookmark: Codable {
    let id: String
    let title: String
    /// In seconds since 1970.
    let added: Double
    let url: String?
    let children: [EngineBookmark]?

    init(_ bookmark: Bookmark) {
        (id, title, added) = (bookmark.id.text, bookmark.title, bookmark.added.timeIntervalSince1970)
        url = bookmark.url?.absoluteString
        children = bookmark.isFolder ? bookmark.children.map(EngineBookmark.init) : nil
    }

    /// Nil when it is broken.
    var bookmark: Bookmark? {
        guard let id = Bookmark.ID(text: id) else { return nil }
        let added = Date(timeIntervalSince1970: added)
        guard let url else { return Bookmark(folder: title, (children ?? []).compactMap(\.bookmark), added: added, id: id) }
        return URL(string: url).map { Bookmark(title, url: $0, added: added, id: id) }
    }
}

extension Bookmarks {
    public var forEngine: Data { (try? JSONEncoder().encode(items.map(EngineBookmark.init))) ?? Data("[]".utf8) }

    /// Nil when it cannot be read.
    public init?(fromEngine data: Data) {
        guard let all = try? JSONDecoder().decode([EngineBookmark].self, from: data) else { return nil }
        self.init(all.compactMap(\.bookmark))
    }
}

/// What an extension did to the bookmarks in the engine.
public struct BookmarkNews: Equatable, Sendable, Decodable {
    public enum Kind: String, Sendable, Decodable { case added, moved, changed, removed, sorted, cleared }
    public var kind: Kind
    public var id: String?
    public var title: String?
    public var added: Double?
    /// Nil for a folder.
    public var url: String?
    /// The folder it is in. Empty for the top.
    public var parent: String?
    /// The one before it. Empty when it is the first, nil at the end.
    public var after: String?
    /// The new order of `parent`.
    public var ids: [String]?
    /// How many pages went with it.
    public var count: Int?

    public static func all(_ data: Data) -> [BookmarkNews]? { try? JSONDecoder().decode([BookmarkNews].self, from: data) }
}

extension Bookmarks {
    /// Does the same here.
    /// - Returns: How many pages it was about. A folder without any counts as one.
    @discardableResult
    public mutating func apply(_ news: [BookmarkNews]) -> Int { news.reduce(0) { $0 + apply($1) } }

    private mutating func apply(_ news: BookmarkNews) -> Int {
        let id = news.id.flatMap(Bookmark.ID.init), known = id.flatMap { self[$0] }
        switch news.kind {
        case .added:
            guard let id, known == nil, let new = news.new(id) else { return 0 }
            place(new, news)
            // Everything in it comes on its own.
            return new.isFolder ? 0 : 1
        case .moved:
            guard let id, let known, !contains(news.folder, in: known) else { return 0 }
            remove([id])
            place(known, news)
            return max(1, known.pages.count)
        case .changed:
            guard let id, known != nil else { return 0 }
            if let title = news.title { rename(id, title) }
            if let url = news.url.flatMap({ URL(string: $0) }) { setURL(url, of: id) }
            return 1
        case .removed:
            guard let id, let known else { return 0 }
            remove([id])
            return max(1, known.pages.count)
        case .sorted:
            let ids = (news.ids ?? []).compactMap(Bookmark.ID.init)
            sort(ids, in: news.folder)
            return ids.count
        case .cleared:
            let count = pages.count
            self = Bookmarks()
            return count
        }
    }

    private func contains(_ folder: Bookmark.ID?, in item: Bookmark) -> Bool {
        folder.map { $0 == item.id || Bookmarks(item.children)[$0] != nil } ?? false
    }

    private mutating func place(_ item: Bookmark, _ news: BookmarkNews) {
        let folder = news.folder.flatMap { self[$0] }
        let around = folder?.children ?? items
        let place: Int? =
            switch news.after {
            case nil: nil
            case "": 0
            case .some(let before): around.firstIndex { $0.id.text == before }.map { $0 + 1 }
            }
        insert([item], in: folder?.id, at: place)
    }
}

extension BookmarkNews {
    fileprivate var folder: Bookmark.ID? { parent.flatMap(Bookmark.ID.init) }

    fileprivate func new(_ id: Bookmark.ID) -> Bookmark? {
        let added = Date(timeIntervalSince1970: added ?? 0)
        guard let url else { return Bookmark(folder: title ?? "", added: added, id: id) }
        return URL(string: url).map { Bookmark(title ?? "", url: $0, added: added, id: id) }
    }
}
