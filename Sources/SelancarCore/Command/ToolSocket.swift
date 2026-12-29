import CryptoKit
import Foundation

/// The little of HTTP and WebSocket (RFC 6455) that `selancar serve` needs. Who may come in is decided here.
public enum ToolSocket {
    public enum Answer: Equatable, Sendable {
        /// The answer that begins the conversation.
        case welcome(String)
        /// The answer to somebody who does not get in. It does not say what was wrong.
        case no(String)
    }

    /// To one that may come in, when there is no room.
    public static let full = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"

    /// - Parameters:
    ///   - head: All lines before the first empty one.
    ///   - token: Has to be the whole path. Only who read it in the terminal knows it.
    public static func answer(_ head: String, port: UInt16, token: String) -> Answer {
        let no = Answer.no("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        var lines = head.components(separatedBy: "\r\n")[...]
        let first = lines.popFirst()?.split(separator: " ", omittingEmptySubsequences: false).map(String.init) ?? []
        var fields: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let mark = line.firstIndex(of: ":") else { return no }
            let name = line[..<mark].lowercased()
            // Two of the same, so that one of us could look at the other one.
            guard fields[name] == nil else { return no }
            fields[name] = line[line.index(after: mark)...].trimmingCharacters(in: .whitespaces)
        }
        // A website can reach this Mac under a name of its own, and always says where it comes from. Programs do not.
        guard first.count == 3, first[0] == "GET", first[2] == "HTTP/1.1",
            ["127.0.0.1:\(port)", "localhost:\(port)"].contains(fields["host"]?.lowercased()), fields["origin"] == nil,
            fields["sec-fetch-mode"] == nil, isSame(first[1], "/" + token)
        else { return no }
        guard fields["upgrade"]?.lowercased() == "websocket", fields["sec-websocket-version"] == "13",
            let key = fields["sec-websocket-key"], Data(base64Encoded: key)?.count == 16
        else { return no }
        let made = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        return .welcome(
            "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(made)\r\n\r\n"
        )
    }

    /// Takes as long for a wrong one as for the right one.
    static func isSame(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    public static func newToken() -> String {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Messages

    public enum Kind: UInt8, Sendable { case more = 0, text = 1, data = 2, close = 8, ping = 9, pong = 10 }

    /// Ours, which carry no mask.
    public static func frame(_ kind: Kind, _ data: Data) -> Data {
        var all = Data([0x80 | kind.rawValue])
        switch data.count {
        case ..<126: all.append(UInt8(data.count))
        case ..<65536: all.append(contentsOf: [126, UInt8(data.count >> 8), UInt8(data.count & 255)])
        default:
            all.append(127)
            all.append(contentsOf: (0..<8).reversed().map { UInt8(truncatingIfNeeded: data.count >> ($0 * 8)) })
        }
        return all + data
    }

    /// Puts the messages of the other side together from their pieces.
    public struct Reader {
        private var whole = Data()
        private var kind: Kind?
        private let limit: Int
        public init(limit: Int) { self.limit = limit }

        /// - Parameter read: So many bytes, or nil when nothing comes any more.
        /// - Returns: Nil when the conversation is over or makes no sense.
        public mutating func next(_ read: (Int) -> Data?) -> (kind: Kind, data: Data)? {
            while let start = read(2).map(Array.init) {
                // Nothing was agreed that would use the other bits, and a program always sends a mask.
                guard start[0] & 0x70 == 0, start[1] & 0x80 != 0, let sort = Kind(rawValue: start[0] & 15) else { return nil }
                let isLast = start[0] & 0x80 != 0, isWord = sort.rawValue >= 8
                var size = Int(start[1] & 127)
                if size >= 126 {
                    guard !isWord, let more = read(size == 126 ? 2 : 8).map(Array.init), more.count == 2 || more[0] < 128 else {
                        return nil
                    }
                    size = more.reduce(0) { $0 << 8 | Int($1) }
                }
                guard size <= limit - whole.count, let mask = read(4).map(Array.init),
                    var data = size == 0 ? Data() : read(size)
                else { return nil }
                data.withUnsafeMutableBytes { for i in 0..<$0.count { $0[i] ^= mask[i & 3] } }
                // A question in between, while a long message is still coming.
                if isWord { return isLast ? (sort, data) : nil }
                // The first piece says what it is, and the others only that they go on.
                guard (sort == .more) == (kind != nil) else { return nil }
                kind = kind ?? sort
                whole += data
                if isLast {
                    defer { (whole, kind) = (Data(), nil) }
                    return (kind ?? .text, whole)
                }
            }
            return nil
        }
    }
}
