import Foundation
import Testing

@testable import SelancarCore

/// Who may come in through `selancar serve`, and what is said there.
struct ToolSocketTests {
    private let token = "abc123"

    private func answer(_ path: String = "/abc123", _ changes: [String: String?] = [:], more: String = "") -> ToolSocket.Answer {
        var fields: [String: String?] = [
            "Host": "127.0.0.1:4000", "Upgrade": "websocket", "Connection": "Upgrade", "Sec-WebSocket-Version": "13",
            "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ==",
        ]
        for (name, value) in changes { fields[name] = value }
        let lines = fields.compactMap { name, value in value.map { "\(name): \($0)" } }
        return ToolSocket.answer("GET \(path) HTTP/1.1\r\n" + lines.joined(separator: "\r\n") + more, port: 4000, token: token)
    }
    private func isIn(_ answer: ToolSocket.Answer) -> Bool { if case .welcome = answer { true } else { false } }

    @Test func `a program with the token gets in`() {
        guard case .welcome(let words) = answer() else { return #expect(Bool(false)) }
        // The example of the standard itself.
        #expect(words.contains("Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo="))
        #expect(isIn(answer("/abc123", ["Host": "localhost:4000"])))
    }

    @Test func `without the token nobody gets in`() {
        for path in ["/", "/abc12", "/abc1234", "/ABC123", "/devtools/browser", "/json/version", "/abc123/", "/abc123?a"] {
            #expect(!isIn(answer(path)), "\(path)")
        }
    }

    @Test func `a website never gets in, not even with the token`() {
        #expect(!isIn(answer("/abc123", ["Origin": "https://example.com"])))
        #expect(!isIn(answer("/abc123", ["Origin": "http://127.0.0.1:4000"])))
        #expect(!isIn(answer("/abc123", ["Origin": "null"])))
        // A name of its own that leads to this Mac.
        #expect(!isIn(answer("/abc123", ["Host": "evil.example:4000"])))
        #expect(!isIn(answer("/abc123", ["Host": "127.0.0.1"])))
        #expect(!isIn(answer("/abc123", ["Host": nil])))
        #expect(!isIn(answer(more: "\r\nHost: evil.example")))
        #expect(!isIn(answer("/abc123", ["Upgrade": nil])))
    }

    @Test func `a token is long and never the same`() {
        #expect(ToolSocket.newToken().count == 64 && ToolSocket.newToken() != ToolSocket.newToken())
    }

    // MARK: Messages

    private func said(_ kind: UInt8, _ text: String, isLast: Bool = true) -> Data {
        let mask: [UInt8] = [1, 2, 3, 4], bytes = Array(text.utf8)
        var all = Data([(isLast ? 0x80 : 0) | kind])
        if bytes.count < 126 {
            all.append(0x80 | UInt8(bytes.count))
        } else {
            all.append(contentsOf: [0x80 | 126, UInt8(bytes.count >> 8), UInt8(bytes.count & 255)])
        }
        return all + mask + Data(bytes.enumerated().map { $1 ^ mask[$0 & 3] })
    }
    private func heard(_ data: Data, limit: Int = 1000) -> [String] {
        var left = data, reader = ToolSocket.Reader(limit: limit), all: [String] = []
        while let (kind, data) = reader.next({ count in
            guard left.count >= count else { return nil }
            defer { left = Data(left.dropFirst(count)) }
            return Data(left.prefix(count))
        }) { all.append("\(kind) \(String(decoding: data, as: UTF8.self))") }
        return all
    }

    @Test func `messages are put together, also around a question in between`() {
        #expect(
            heard(said(1, "one") + said(1, "tw", isLast: false) + said(9, "?") + said(0, "o")) == [
                "text one", "ping ?", "text two",
            ])
        #expect(heard(said(1, String(repeating: "a", count: 300))).first?.count == 305)
    }

    @Test func `what makes no sense ends it`() {
        #expect(heard(said(1, "too long"), limit: 4) == [])
        #expect(heard(said(0, "a piece of nothing")) == [])
        #expect(heard(Data([0x81, 1, 65])) == [], "without a mask")
        #expect(heard(said(1, "a", isLast: false) + said(1, "b")) == [])
    }

    @Test func `ours carry their length`() {
        #expect(ToolSocket.frame(.text, Data("hi".utf8)) == Data([0x81, 2, 104, 105]))
        #expect(Array(ToolSocket.frame(.text, Data(count: 300)).prefix(4)) == [0x81, 126, 1, 44])
        #expect(Array(ToolSocket.frame(.text, Data(count: 70000)).prefix(10)) == [0x81, 127, 0, 0, 0, 0, 0, 1, 0x11, 0x70])
    }

    // MARK: Lists

    @Test func `robots txt is kept to`() throws {
        let rules = RobotsRules(
            """
            User-agent: other
            Disallow: /
            User-agent: *
            Crawl-delay: 5
            Disallow: /private # not for programs
            Allow: /private/open
            Disallow: /*.pdf$
            """)
        func allows(_ path: String) throws -> Bool { rules.allows(try #require(URL(string: "https://example.com" + path))) }
        #expect(try allows("") && allows("/a") && allows("/private/open/1") && allows("/a.pdf?x"))
        #expect(try !allows("/private") && !allows("/private/1") && !allows("/b/a.pdf"))
        #expect(rules.pause == 5)
        #expect(RobotsRules("User-agent: *\nDisallow: /\nUser-agent: Selancar\nDisallow:").allows(URL(string: "https://a.com/")!))
        #expect(!RobotsRules.closed.allows(URL(string: "https://a.com/x")!))
        #expect(RobotsRules("").allows(URL(string: "https://a.com/")!))
    }

    @Test func `a list holds each address once`() {
        let (urls, wrong) = WebCommand.addresses(
            "# mine\nexample.com\n\n https://example.com \nfile:///etc/passwd\nexample.com/a")
        #expect(
            urls.map(\.absoluteString) == ["https://example.com", "https://example.com/a"] && wrong == ["file:///etc/passwd"])
    }

    @Test func `serve takes a port and nothing else`() {
        #expect(WebCommand.read(["serve"]) == .serve(port: 0) && WebCommand.read(["serve", "--port=4000"]) == .serve(port: 4000))
        for words in [["serve", "--port", "80"], ["serve", "--my-profile"], ["serve", "example.com"]] {
            guard case .wrong = WebCommand.read(words) else { return #expect(Bool(false), "\(words)") }
        }
    }
}
