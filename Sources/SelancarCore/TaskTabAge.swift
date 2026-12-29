import Foundation

/// When the tabs AI opened close by themselves.
public enum TaskTabAge {
    /// Hours after a task was last used. 0 is never.
    public static let choices = [12, 24, 72, 168, 0]

    /// The tabs of tasks nobody used for this long. A task is used as a whole: a message, a step of AI, or a look at one of its
    /// pages keeps them all.
    /// - Parameter used: When something last happened in the chat of a task. Nil for a task whose tabs are not to be touched.
    public static func unused(
        _ tabs: [BrowserTab], for age: TimeInterval, now: Date, used: (_ task: String) -> Date?
    ) -> [TabID] {
        Dictionary(grouping: tabs.filter { $0.task != nil }) { $0.task ?? "" }.flatMap { task, tabs -> [TabID] in
            guard let chat = used(task) else { return [] }
            let last = tabs.map(\.lastUsed).reduce(chat, max)
            return now.timeIntervalSince(last) >= age ? tabs.map(\.id) : []
        }
    }
}

/// Two pages AI thinks belong together, with the names the browser has for them.
public struct PagePair: Equatable, Sendable {
    public let left, right: ClosedPages.Page
    public init(_ left: ClosedPages.Page, _ right: ClosedPages.Page) { (self.left, self.right) = (left, right) }
}

/// The pages AI had open for a task that are closed now. The chat still lists them, and a click opens one again.
public struct ClosedPages: Codable, Equatable, Sendable {
    public struct Page: Codable, Equatable, Sendable, Identifiable {
        /// Of the tab it was.
        public let id: TabID
        public let url: URL
        public let title: String

        public init(id: TabID, url: URL, title: String) {
            self.id = id
            self.url = url
            self.title = title
        }

        public var displayTitle: String { title.isEmpty ? (url.siteName) : title }
    }

    /// More than anybody looks through. The oldest go first.
    static let most = 50
    /// By task, the one that was closed last at the end.
    public private(set) var tasks: [String: [Page]] = [:]

    public init() {}

    public mutating func add(_ pages: [Page], of task: String) {
        guard !pages.isEmpty else { return }
        let new = Set(pages.map(\.id))
        tasks[task] = ((tasks[task] ?? []).filter { !new.contains($0.id) } + pages).suffix(Self.most)
    }

    public mutating func remove(_ id: TabID, of task: String) {
        tasks[task]?.removeAll { $0.id == id }
        if tasks[task]?.isEmpty == true { tasks[task] = nil }
    }

    public mutating func remove(task: String) { tasks[task] = nil }

    /// Chats that are gone take their pages along.
    public mutating func keep(only known: (String) -> Bool) { tasks = tasks.filter { known($0.key) } }

    /// What was closed before the file was read.
    public mutating func merge(_ saved: ClosedPages) {
        for (task, pages) in saved.tasks {
            let new = tasks[task] ?? []
            tasks[task] = nil
            add(pages, of: task)
            add(new, of: task)
        }
    }
}
