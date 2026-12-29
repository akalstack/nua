import Foundation

/// A page as it was written out in pieces, see `PageScript.write`.
public struct WrittenPage: Codable, Equatable, Sendable {
    public struct Block: Codable, Equatable, Sendable {
        public var text: String
        /// Where it lies around the main text, or empty.
        public var around: String
        /// It follows without an empty line, as the points of a list do.
        public var tight: Bool

        public init(text: String, around: String = "", tight: Bool = false) {
            (self.text, self.around, self.tight) = (text, around, tight)
        }
    }

    public var url: String
    public var title: String
    public var blocks: [Block]
    public var isCut: Bool

    public init(url: String, title: String, blocks: [Block], isCut: Bool = false) {
        (self.url, self.title, self.blocks, self.isCut) = (url, title, blocks, isCut)
    }

    /// The main text, or all of it when none was marked.
    public var text: String {
        blocks.filter(\.around.isEmpty).enumerated().reduce(into: "") { text, next in
            if next.offset > 0 { text += next.element.tight ? "\n" : "\n\n" }
            text += next.element.text
        }
    }
    /// How many characters lie around it.
    public var leftOut: Int { blocks.reduce(0) { $0 + ($1.around.isEmpty ? 0 : $1.text.count) } }
}
