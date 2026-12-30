import Foundation

/// What Return does with words that are no address.
public enum ReturnRule: String, Codable, CaseIterable, Sendable {
    case automatic, search, ask

    public var title: String {
        switch self {
        case .automatic: say("Automatic")
        case .search: say("Always search")
        case .ask: say("Always ask AI")
        }
    }

    /// Without AI chat there is nobody to ask.
    public static func offered(allowsAI: Bool) -> [ReturnRule] { allCases.filter { $0 != .ask || allowsAI } }
}

/// Where the person sent words when that was not what Selancar had chosen. The same or very similar words go there the next
/// time. It stays on this Mac, in the profile, and goes with the history.
public struct ReturnHabits: Codable, Equatable, Sendable {
    static let most = 300, longest = 200

    private struct Seen: Codable, Equatable, Sendable {
        var words: [String]
        var isForAI: Bool
        var last: Date
    }
    private var seen: [Seen] = []

    public init() {}

    public var isEmpty: Bool { seen.isEmpty }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(
            String.init)
    }

    /// - Parameter kind: Searching or asking. Everything else is no choice between the two.
    public mutating func remember(_ text: String, _ kind: Destination.Kind, at now: Date = .now) {
        let words = Self.words(text)
        guard kind != .open, !words.isEmpty, text.count <= Self.longest else { return }
        // The new choice counts for everything that was like it, or an old one could win again.
        seen.removeAll { Self.likeness($0.words, words) != nil }
        seen.append(Seen(words: words, isForAI: kind == .ask, last: now))
        if seen.count > Self.most { seen.removeFirst(seen.count - Self.most) }
    }

    public func kind(for text: String) -> Destination.Kind? {
        guard !seen.isEmpty, text.count <= Self.longest else { return nil }
        let words = Self.words(text)
        var best: (likeness: Double, isForAI: Bool)?
        for one in seen {
            if let likeness = Self.likeness(one.words, words), likeness >= best?.likeness ?? 0 { best = (likeness, one.isForAI) }
        }
        return best.map { $0.isForAI ? .ask : .search }
    }

    /// Half typed, it may become something that went to AI before. Then nobody else hears of it.
    func mayBecomeQuestion(_ text: String) -> Bool {
        let words = Self.words(text)
        guard let last = words.last else { return false }
        return seen.contains { one in
            one.isForAI && one.words.count >= words.count && one.words.prefix(words.count - 1) == words.dropLast()
                && one.words[words.count - 1].hasPrefix(last)
        }
    }

    /// How much two texts have in common, from three quarters of their words on. Of a few words each one counts.
    private static func likeness(_ one: [String], _ other: [String]) -> Double? {
        if one == other { return 1 }
        let one = Set(one), other = Set(other)
        guard min(one.count, other.count) > 2 else { return nil }
        let share = Double(one.intersection(other).count) / Double(one.union(other).count)
        return share >= 0.75 ? share : nil
    }

    /// What was searched for on a page that is deleted from the history.
    public mutating func forget(_ texts: [String]) {
        let gone = Set(texts.map(Self.words))
        seen.removeAll { gone.contains($0.words) }
    }

    /// - Parameter start: Nil forgets everything.
    public mutating func forget(since start: Date?) {
        if let start { seen.removeAll { $0.last >= start } } else { seen = [] }
    }
}
