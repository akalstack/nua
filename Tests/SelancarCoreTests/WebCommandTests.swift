import Foundation
import Testing

@testable import SelancarCore

/// What people and scripts type after `selancar`.
struct WebCommandTests {
    private func taken(_ words: String...) throws -> WebCommand {
        guard case .take(let command) = WebCommand.read(words) else {
            throw PullSpec.Wrong(words: "\(WebCommand.read(words))")
        }
        return command
    }

    @Test func `the options may stand before and after the address`() throws {
        let command = try taken("markdown", "--timeout=5", "example.com/a", "-o", "page.md", "--wait-for", "main h1", "--json")
        #expect(command.url.absoluteString == "https://example.com/a")
        #expect(command.output == "page.md" && command.waitsFor == "main h1" && command.seconds == 5 && command.asJSON)
        #expect(!command.usesMyProfile && !command.mayBeLocal)
    }

    @Test(arguments: [
        "file:///etc/passwd", "chrome://settings", "selancar://history", "javascript:alert(1)", "data:text/html,hi",
        "about:blank",
        "https://user:word@example.com", "https://", "ftp://example.com",
    ])
    func `only websites are opened`(address: String) {
        guard case .wrong = WebCommand.read(["text", address]) else { return #expect(Bool(false), "\(address) was taken") }
    }

    @Test(arguments: [
        ["nothing", "example.com"], ["text"], ["text", "a.com", "b.com"], ["text", "a.com", "--nothing"],
        ["text", "a.com", "--timeout", "0"], ["screenshot", "a.com", "--json"], ["screenshot", "a.com", "--size", "10x10"],
        ["extract", "a.com"], ["extract", "a.com", "--spec", "[]"], ["text", "a.com", "--csv"], ["text", "a.com", "-o"],
    ])
    func `a mistake is named and nothing is opened`(words: [String]) {
        guard case .wrong(let why) = WebCommand.read(words) else { return #expect(Bool(false), "\(words) was taken") }
        #expect(!why.isEmpty)
    }

    @Test func `help comes for nothing and for a question`() {
        #expect(WebCommand.read([]) == .help)
        #expect(WebCommand.read(["pdf", "--help"]) == .help)
        #expect(WebCommand.read(["--version"]) == .version)
    }

    @Test func `what to take keeps its order, and can be an attribute`() throws {
        let spec = try PullSpec(#"{"rows": "li.item", "name": "h3", "link": "a@href", "all": "."}"#)
        #expect(spec.rows == "li.item")
        #expect(spec.columns.map(\.name) == ["name", "link", "all"])
        #expect(spec.columns[1].selector == "a" && spec.columns[1].attribute == "href")
    }

    @Test(
        arguments: [
            ([127, 0, 0, 1], true), ([10, 1, 2, 3], true), ([172, 20, 0, 1], true), ([192, 168, 1, 1], true),
            ([169, 254, 169, 254], true),
            ([100, 100, 0, 1], true), ([8, 8, 8, 8], false), ([172, 32, 0, 1], false),
            ([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], true),
            ([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 192, 168, 0, 1], true),
            ([0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], true),
            ([0x26, 0x06, 0x47, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], false),
        ] as [([UInt8], Bool)])
    func `addresses of this Mac and the home network are known`(address: [UInt8], isLocal: Bool) {
        #expect(LocalAddress.isLocal(address) == isLocal)
    }

    @Test func `names of the home network are known`() {
        #expect(["localhost", "printer", "nas.local", "a.localhost", "router.home.arpa"].allSatisfy(LocalAddress.isLocal(host:)))
        #expect(!LocalAddress.isLocal(host: "example.com") && !LocalAddress.isLocal(host: "local.example.com"))
    }

    @Test func `what lies around the main text is left out and counted`() {
        let page = WrittenPage(
            url: "", title: "",
            blocks: [
                .init(text: "Menu", around: "menu"), .init(text: "# Tides"), .init(text: "- one"),
                .init(text: "- two", tight: true),
            ])
        #expect(page.text == "# Tides\n\n- one\n- two" && page.leftOut == 4)
    }
}
