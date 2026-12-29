import Foundation

/// What to take out of a page, by CSS selectors: one value for each name, or a list of rows.
///
///     {"title": "h1", "picture": "img.main@src"}
///     {"rows": ".product", "name": "h3", "price": ".price", "link": "a@href"}
///
/// "@" takes an attribute instead of the words. "" or "." is the row itself.
public struct PullSpec: Equatable, Sendable {
    public struct Column: Equatable, Sendable, Codable {
        public var name: String
        public var selector: String
        public var attribute: String?

        /// - Parameter written: Such as "h3 a" or "a@href".
        public init(name: String, written: String) {
            let parts = written.wholeMatch(of: /(.*)@([\w:-]+)/)
            self.name = name
            selector = (parts.map { String($0.1) } ?? written).trimmingCharacters(in: .whitespaces)
            attribute = parts.map { $0.2.lowercased() }
        }
    }
    public struct Wrong: Error { public let words: String }

    public var rows: String?
    public var columns: [Column]

    public init(rows: String?, columns: [Column]) { (self.rows, self.columns) = (rows, columns) }

    public init(_ json: String) throws(Wrong) {
        // A dictionary has no order, and the columns should come as they were written.
        guard let all = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], !all.isEmpty else {
            throw Wrong(words: say("The spec is no JSON object, such as {\"title\": \"h1\"}."))
        }
        guard let given = all as? [String: String] else {
            throw Wrong(words: say("Each name in the spec needs a CSS selector as text."))
        }
        rows = given["rows"]
        columns = given.filter { $0.key != "rows" }.map(Column.init(name:written:))
        guard (1...50).contains(columns.count) else { throw Wrong(words: say("The spec needs 1 to 50 names.")) }
        func place(_ name: String) -> String.Index {
            let quoted = (try? JSONEncoder().encode(name)).map { String(decoding: $0, as: UTF8.self) } ?? name
            return json.range(of: quoted)?.lowerBound ?? json.endIndex
        }
        columns.sort { (place($0.name), $0.name) < (place($1.name), $1.name) }
    }

    /// For the script in the page.
    public var json: String {
        struct All: Encodable { let rows: String?, columns: [Column] }
        return (try? JSONEncoder().encode(All(rows: rows, columns: columns))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
