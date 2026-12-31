/// A text that is read aloud, in the pieces a voice gets one after the other.
public struct SpokenText: Equatable, Sendable {
    public struct Piece: Equatable, Sendable {
        public var text: String
        /// Which block of the page it is, so that the page can mark it. Nil for a title or selected text.
        public var block: Int?
    }
    public let pieces: [Piece]
    public private(set) var index = 0
    /// Where in the piece the voice is, in the units a voice counts in.
    public private(set) var offset = 0

    /// - Returns: Nil when there is nothing to say.
    public init?(title: String = "", blocks: [String], areOfPage: Bool = true) {
        var all = blocks.enumerated().map { Piece(text: $1, block: areOfPage ? $0 : nil) }
        if !title.isEmpty { all.insert(Piece(text: title, block: nil), at: 0) }
        pieces = all.compactMap { piece in
            let words = piece.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // A star or a line between two parts is nothing to say.
            guard words.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            return Piece(text: words, block: piece.block)
        }
        guard !pieces.isEmpty else { return nil }
    }

    public init?(selected: String) { self.init(blocks: selected.components(separatedBy: .newlines), areOfPage: false) }

    public var piece: Piece { pieces[index] }
    /// What is left of this piece, from the word the voice is at.
    public var rest: String {
        let text = piece.text
        guard offset > 0, let start = String.Index(utf16Offset: offset, in: text).samePosition(in: text) else { return text }
        return String(text[start...])
    }

    public mutating func spoke(to offset: Int) { self.offset = min(max(offset, 0), piece.text.utf16.count) }

    /// - Returns: False at the end.
    public mutating func goOn() -> Bool {
        guard index + 1 < pieces.count else { return false }
        (index, offset) = (index + 1, 0)
        return true
    }

    /// As in music: first to the beginning of this one, and from there to the one before.
    public mutating func goBack() {
        if offset < 40, index > 0 { index -= 1 }
        offset = 0
    }
}

extension String.Index {
    fileprivate init(utf16Offset offset: Int, in text: String) {
        self = text.utf16.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex) ?? text.endIndex
    }
}

public enum ReadingPace: Double, CaseIterable, Sendable, Codable {
    case slower = 0.75, usual = 1, faster = 1.25, fast = 1.5, faster2 = 1.75, double = 2

    /// What macOS calls this. Measured with its English voice, because its numbers do not grow evenly.
    public var rate: Float {
        switch self {
        case .slower: 0.3
        case .usual: 0.5
        case .faster: 0.54
        case .fast: 0.59
        case .faster2: 0.63
        case .double: 0.68
        }
    }
}
