import Foundation
import Testing

@testable import SelancarCore

struct PutBackTests {
    @Test func `what was taken out is back between its neighbors, and what came meanwhile stays`() {
        let old = Array("abcdef")
        var list = Array("acf")
        list.putBack(from: old, \.self)
        #expect(String(list) == "abcdef")
        list = Array("xfay")
        list.putBack(from: old, \.self) { "bc".contains($0) }
        #expect(String(list) == "xfabcy")
        list = []
        list.putBack(from: old, \.self)
        #expect(String(list) == "abcdef")
    }

    @Test func `a learned Quick Link is back, may be learned again, and keeps what was learned since`() throws {
        var book = QuickLinkBook()
        func learn(_ code: String, _ site: String) {
            book.learn(URL(string: "https://\(site)/browse/\(code)")!, title: "[\(code)] Tides - Jira")
        }
        learn("PROJ-1", "one.example")
        learn("BOAT-1", "two.example")
        let old = book, gone = try #require(book.links.first)
        book.remove(gone.id)
        learn("WIND-1", "three.example")
        book.putBack(from: old)
        #expect(book.links.map(\.host) == ["one.example", "two.example", "three.example"])
        book.forget(site: "one.example")
        learn("PROJ-2", "one.example")
        #expect(book.links.last?.host == "one.example", "removed it would never be learned again")
    }
}
