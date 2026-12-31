import Foundation

/// What a site asks programs to leave alone, in its robots.txt (RFC 9309). Lists of addresses keep to it.
public struct RobotsRules: Equatable, Sendable {
    private struct Rule: Equatable, Sendable {
        let path: String
        let allows: Bool
    }
    private var rules: [Rule] = []
    /// Seconds between two pages, when the site asks for more than we wait anyway.
    public private(set) var pause: Double?

    /// For a site that cannot say what it wants.
    public static let closed: RobotsRules = {
        var rules = RobotsRules("")
        rules.rules = [Rule(path: "/", allows: false)]
        return rules
    }()

    /// The lines for "nua" or its name from before, "selancar", or else those for everybody.
    public init(_ text: String) {
        var groups: [(names: [String], rules: [Rule], pause: Double?)] = [], isNaming = false
        for line in text.split(whereSeparator: \.isNewline) {
            let said = line.prefix { $0 != "#" }
            guard let mark = said.firstIndex(of: ":") else { continue }
            let name = said[..<mark].trimmingCharacters(in: .whitespaces).lowercased()
            let value = said[said.index(after: mark)...].trimmingCharacters(in: .whitespaces)
            if name == "user-agent" {
                if !isNaming { groups.append(([], [], nil)) }
                groups[groups.count - 1].names.append(value.lowercased())
                isNaming = true
                continue
            }
            guard !groups.isEmpty else { continue }
            isNaming = false
            switch name {
            case "allow", "disallow":
                if !value.isEmpty { groups[groups.count - 1].rules.append(Rule(path: value, allows: name == "allow")) }
            case "crawl-delay": groups[groups.count - 1].pause = Double(value).flatMap { $0 >= 0 ? min($0, 60) : nil }
            default: break
            }
        }
        let own = groups.filter { $0.names.contains("nua") || $0.names.contains(OldName.robot) }
        let meant = own.isEmpty ? groups.filter { $0.names.contains("*") } : own
        rules = meant.flatMap(\.rules)
        pause = meant.compactMap(\.pause).max()
    }

    /// The longest line that fits counts, and of two equal ones the one that allows.
    public func allows(_ url: URL) -> Bool {
        var path = url.path(percentEncoded: true)
        if path.isEmpty { path = "/" }
        if let query = url.query(percentEncoded: true) { path += "?" + query }
        let fitting = rules.filter { Self.fits(Array($0.path.utf8), Array(path.utf8)) }
        guard let best = fitting.max(by: { ($0.path.utf8.count, $0.allows ? 1 : 0) < ($1.path.utf8.count, $1.allows ? 1 : 0) })
        else {
            return true
        }
        return best.allows
    }

    /// "*" stands for anything, and "$" at the end for the end. Never slower than one length times the other.
    private static func fits(_ rule: [UInt8], _ path: [UInt8]) -> Bool {
        var rule = rule[...]
        let isWhole = rule.last == UInt8(ascii: "$")
        if isWhole { rule = rule.dropLast() }
        var places: Set<Int> = [0]
        for sign in rule {
            if sign == UInt8(ascii: "*") {
                guard let first = places.min() else { return false }
                places = Set(first...path.count)
            } else {
                places = Set(places.compactMap { $0 < path.count && path[$0] == sign ? $0 + 1 : nil })
            }
            if places.isEmpty { return false }
        }
        return !isWhole || places.contains(path.count)
    }
}
