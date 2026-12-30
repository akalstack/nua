import Foundation

/// The profile of Selancar that an import goes into.
public enum ImportGoal: Hashable, Sendable {
    case profile(Profile.ID)
    /// It is made when the import begins.
    case new(String)

    /// What stands there until the person chooses: where the same one went before, then the profile with the same name, then
    /// the one in view.
    public static func suggested(
        for source: String, in profiles: [Profile], current: Profile.ID, before: Profile.ID? = nil
    ) -> ImportGoal {
        if let before, profiles.contains(where: { $0.id == before }) { return .profile(before) }
        return .profile(same(as: source, in: profiles)?.id ?? current)
    }

    /// Offered below the profiles there are. Nil when one is called like that already.
    public static func new(for source: String, in profiles: [Profile]) -> ImportGoal? {
        let name = String(source.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        return name.isEmpty || same(as: name, in: profiles) != nil ? nil : .new(name)
    }

    private static func plain(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private static func same(as name: String, in profiles: [Profile]) -> Profile? {
        profiles.first { plain($0.displayName) == plain(name) }
    }

    public static func isSameName(_ one: String, _ other: String) -> Bool { plain(one) == plain(other) }
}

/// Which profile of another browser went into which profile here, so the next time begins with both sides.
public struct ImportPairs: Codable, Equatable, Sendable {
    public struct Source: Codable, Hashable, Sendable {
        public var browser: String
        /// The name of its folder.
        public var profile: String
        public init(browser: String, profile: String) { (self.browser, self.profile) = (browser, profile) }
    }
    private struct Pair: Codable, Equatable, Sendable {
        var source: Source
        var goal: Profile.ID
    }
    /// The last one at the end.
    private var pairs: [Pair] = []

    public init() {}

    public mutating func remember(_ source: Source, into goal: Profile.ID) {
        pairs.removeAll { $0.source == source }
        pairs.append(Pair(source: source, goal: goal))
    }
    public mutating func forget(_ goal: Profile.ID) { pairs.removeAll { $0.goal == goal } }
    public func goal(of source: Source) -> Profile.ID? { pairs.last { $0.source == source }?.goal }
    public func source(into goal: Profile.ID) -> Source? { pairs.last { $0.goal == goal }?.source }
}
