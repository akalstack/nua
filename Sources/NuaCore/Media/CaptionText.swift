/// What was just said, for the captions. Only the newest words are kept, and nothing is written down anywhere.
public struct CaptionText: Equatable, Sendable {
    private var said = ""
    /// What the Mac thinks it hears now. It may still change its mind.
    private var hears = ""
    private let limit: Int

    public init(limit: Int = 220) { self.limit = limit }

    public mutating func heard(_ words: String, isFinal: Bool) {
        if isFinal { (said, hears) = (said + words, "") } else { hears = words }
        said = Self.end(of: said, limit)
    }

    public var words: String { Self.end(of: said + hears, limit).trimmingPrefix(while: \.isWhitespace).description }
    public var isEmpty: Bool { words.isEmpty }

    /// Never begins in the middle of a word.
    private static func end(of text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.suffix(limit)
        guard let space = end.firstIndex(where: \.isWhitespace) else { return String(end) }
        return String(end[space...])
    }

    /// The language to listen for, out of those this Mac knows.
    /// - Parameters:
    ///   - wanted: The best one first, such as "en-GB" or "id".
    ///   - known: As macOS names them, such as "en_US".
    public static func language(_ wanted: [String], among known: [String]) -> String? {
        func same(_ one: String) -> String { one.replacingOccurrences(of: "_", with: "-").lowercased() }
        // The largest country of a language is its usual form.
        let usual = ["en": "en-us", "de": "de-de", "es": "es-es", "fr": "fr-fr", "pt": "pt-br", "zh": "zh-cn", "it": "it-it"]
        for want in wanted {
            if let exact = known.first(where: { same($0) == same(want) }) { return exact }
            let base = PageLanguage.base(want), close = known.filter { PageLanguage.base($0) == base }
            if let one = close.first(where: { same($0) == usual[base] }) ?? close.min() { return one }
        }
        return nil
    }
}
