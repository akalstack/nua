import Foundation

/// How the person wants the models of one AI to be listed. Empty, everything is as the AI says.
///
/// It only knows IDs. What an AI does not name for the moment stays in here, so nothing is lost while it is signed out or
/// its list cannot be loaded.
public struct ModelChoices: Codable, Equatable, Sendable {
    /// One the AI takes but does not name.
    public struct Added: Codable, Equatable, Sendable {
        public var id: String
        public var canAct: Bool
        public var readsPictures: Bool

        public init(id: String, canAct: Bool = true, readsPictures: Bool = false) {
            (self.id, self.canAct, self.readsPictures) = (id, canAct, readsPictures)
        }
    }

    private var hidden: [String] = []
    /// The person hid them all. Only these came back, and new ones stay hidden.
    private var shown: [String]?
    private var order: [String] = []
    public private(set) var added: [Added] = []
    private var names: [String: String] = [:]

    public init() {}

    public var isUsual: Bool { self == ModelChoices() }

    // MARK: Listed or not

    public var hidesNew: Bool { shown != nil }

    public func isHidden(_ id: String) -> Bool { shown.map { !$0.contains(id) } ?? hidden.contains(id) }

    /// - Parameter all: Every model there is. When the last one of them is hidden, new ones stay hidden too.
    public mutating func setHidden(_ isHidden: Bool, _ id: String, of all: [String]) {
        if shown != nil {
            shown?.removeAll { $0 == id }
            if !isHidden { shown?.append(id) }
        } else {
            hidden.removeAll { $0 == id }
            if isHidden { hidden.append(id) }
            if !all.isEmpty, all.allSatisfy(hidden.contains) { hideAll() }
        }
    }

    /// - Parameter kept: The one new chats begin with stays.
    public mutating func hideAll(except kept: String? = nil) { (hidden, shown) = ([], kept.map { [$0] } ?? []) }

    public mutating func showAll() { (hidden, shown) = ([], nil) }

    // MARK: Order

    /// Theirs first. One the person never saw stands right behind the one it follows in the list of its AI.
    public func arranged(_ all: [String]) -> [String] {
        order.isEmpty ? all : Self.merged(all, into: order.filter(Set(all).contains))
    }

    /// Moves one by some places among those that are listed together.
    /// - Parameter group: Those it can move among, in the order they are seen.
    public mutating func move(_ id: String, by steps: Int, among group: [String], of all: [String]) {
        guard let from = group.firstIndex(of: id) else { return }
        let to = min(max(from + steps, 0), group.count - 1)
        guard to != from else { return }
        var next = arranged(all)
        next.removeAll { $0 == id }
        guard let place = next.firstIndex(of: group[to]) else { return }
        next.insert(id, at: to > from ? place + 1 : place)
        order = Self.merged(order, into: next)
    }

    private static func merged(_ all: [String], into order: [String]) -> [String] {
        var result = order, known = Set(order), before: String?
        for id in all {
            if known.insert(id).inserted {
                let place = before.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                result.insert(id, at: place)
            }
            before = id
        }
        return result
    }

    // MARK: Added by its ID

    public mutating func add(_ model: Added) {
        added.removeAll { $0.id == model.id }
        added.append(model)
        // Who adds one wants to see it.
        hidden.removeAll { $0 == model.id }
        if shown?.contains(model.id) == false { shown?.append(model.id) }
    }

    public mutating func remove(_ id: String) {
        added.removeAll { $0.id == id }
        hidden.removeAll { $0 == id }
        shown?.removeAll { $0 == id }
        order.removeAll { $0 == id }
        names[id] = nil
    }

    // MARK: Names of their own

    public func name(of id: String) -> String? { names[id] }

    /// Without words it has its real name again.
    public mutating func setName(_ name: String, of id: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[id] = name.isEmpty ? nil : String(name.prefix(60))
    }
}

/// By the ID of their AI.
public typealias ModelLists = [String: ModelChoices]
