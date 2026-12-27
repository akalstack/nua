/// One of the pictures below the input of a new tab: a place of Selancar, or one thing the person made. Never a website,
/// because the sidebar has those.
public enum StartShortcut: Hashable, Sendable {
    case skills, routines, tasks, gallery, chat, bookmarks, history, downloads, passwords
    /// By their ids.
    case skill(String), routine(String), macro(String)

    /// Those everybody has, in the order they are offered.
    public static let places: [StartShortcut] = [
        .skills, .routines, .tasks, .gallery, .chat, .bookmarks, .history, .downloads, .passwords,
    ]

    /// It is something the person made, which can be gone.
    public var isOwn: Bool {
        switch self {
        case .skill, .routine, .macro: true
        default: false
        }
    }

    /// In the file of the look.
    var text: String {
        switch self {
        case .skill(let id): "skill:" + id
        case .routine(let id): "routine:" + id
        case .macro(let id): "macro:" + id
        default: "\(self)"
        }
    }

    init?(text: String) {
        if let place = Self.places.first(where: { $0.text == text }) { self = place; return }
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[1].count <= 200 else { return nil }
        switch parts[0] {
        case "skill": self = .skill(parts[1])
        case "routine": self = .routine(parts[1])
        case "macro": self = .macro(parts[1])
        default: return nil
        }
    }
}

/// The ones a person chose, in their order. There is always one at least: without any, the row is hidden instead.
public struct StartShortcuts: Hashable, Sendable {
    /// Agreed with the owner on 2026-12-27.
    public static let most = 4
    public static let usual = StartShortcuts([.skills, .routines, .tasks, .gallery])

    public private(set) var all: [StartShortcut]

    /// Each only once.
    public init(_ all: [StartShortcut]) {
        let once = all.reduce(into: [StartShortcut]()) { if !$0.contains($1) { $0.append($1) } }
        self.all = Array((once.isEmpty ? [.skills, .routines, .tasks, .gallery] : once).prefix(Self.most))
    }

    public var hasRoom: Bool { all.count < Self.most }

    /// To the place of another one. What is hidden now, such as without AI, keeps its place between the others.
    public mutating func move(_ one: StartShortcut, to other: StartShortcut) {
        guard one != other, let from = all.firstIndex(of: one), let to = all.firstIndex(of: other) else { return }
        all.insert(all.remove(at: from), at: to)
    }

    /// One that is there already changes places with it.
    public mutating func change(_ one: StartShortcut, to new: StartShortcut) {
        guard one != new, let index = all.firstIndex(of: one) else { return }
        if let other = all.firstIndex(of: new) { all[other] = one }
        all[index] = new
    }

    public mutating func add(_ new: StartShortcut) {
        if hasRoom, !all.contains(new) { all.append(new) }
    }

    /// The last one stays. Who takes that away too hides the row.
    public mutating func remove(_ one: StartShortcut) {
        if all.count > 1 { all.removeAll { $0 == one } }
    }

    /// With a usual one in the place of each that is gone, so there is never a button that does nothing.
    public func filled(isThere: (StartShortcut) -> Bool) -> StartShortcuts {
        var filled = all, free = Self.usual.all.filter { !all.contains($0) }
        for (index, one) in all.enumerated() where one.isOwn && !isThere(one) && !free.isEmpty {
            filled[index] = free.removeFirst()
        }
        return StartShortcuts(filled)
    }
}

extension StartShortcuts: Codable {
    public init(from decoder: any Decoder) throws {
        let names = try [Lenient<String>](from: decoder)
        self.init(names.compactMap(\.value).compactMap(StartShortcut.init(text:)))
    }
    public func encode(to encoder: any Encoder) throws { try all.map(\.text).encode(to: encoder) }
}
