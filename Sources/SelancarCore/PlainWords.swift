import Foundation

extension String {
    /// An answer of AI where only plain words fit: without stars, hashes and the addresses behind links.
    public var withoutMarkdown: String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let words = line.replacing(/^\s{0,3}#{1,6}\s+/, with: "")
            return (try? AttributedString(markdown: String(words), options: options)).map { String($0.characters) }
                ?? String(words)
        }
        .joined(separator: "\n")
    }
}
