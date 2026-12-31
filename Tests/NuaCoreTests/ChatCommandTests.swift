import Foundation
import Testing

@testable import SelancarCore

struct ChatCommandTests {
    private let skills = [
        SkillItem(id: "1", name: "explain-simply", title: "Explain simply"),
        SkillItem(id: "2", name: "clear-2", title: "Clear", about: "Makes a text clear."),
        SkillItem(id: "3", name: "compare", title: "Compare offers"),
    ]

    private func ids(_ query: String, _ commands: [ChatCommand] = ChatCommand.allCases) -> [String] {
        SlashRow.rows(commands: commands, skills: skills, on: nil, query: query).map(\.id)
    }

    @Test func `with only a slash the commands come first and the skills below them`() {
        let rows = SlashRow.rows(commands: [.clear, .model], skills: skills, on: nil)
        #expect(rows.prefix(2).map(\.id) == ["/clear", "/model"] && rows.count == 5)
        #expect(rows.map(\.heading) == ["Commands", nil, "All skills", nil, nil])
    }

    @Test func `both of its words find a command`() {
        #expect(ids("clear").first == "/clear" && ids("new") == ["/clear"] && ids("ne").first == "/clear")
    }

    @Test func `the best match of both comes first`() {
        #expect(ids("comp").first == "3")
        #expect(ids("help") == ["/help"])
        #expect(ids("co").prefix(2) == ["/continue", "/copy"] && ids("co").contains("3"))
    }

    @Test func `a skill that is called like a command stays, and says what it is`() throws {
        let rows = SlashRow.rows(commands: [.clear], skills: skills, on: nil, query: "clear")
        #expect(rows.map(\.id) == ["/clear", "2"])
        #expect(rows.map(\.hasTwin) == [false, true])
    }

    /// Return runs the first row at once.
    @Test(arguments: ["cleat", "deleet", "lear", "etc", "2027", "zzqq"])
    func `a word with a typo or the middle of a word is no command`(query: String) {
        #expect(!ids(query).contains { $0.hasPrefix("/") })
    }

    @Test func `a command that makes no sense now is not in the list`() {
        #expect(ids("stop", [.model]).isEmpty)
    }

    @Test func `other words find a command too`() {
        #expect(ids("erase") == ["/delete"] && ids("fresh") == ["/clear"] && ids("resume") == ["/continue"])
    }

    @Test(arguments: [
        ("hapus", ChatCommand.delete), ("hapus", .clear), ("berhenti", .stop), ("salin", .copy), ("bantuan", .help),
    ])
    func `Indonesian has words for them`(word: String, command: ChatCommand) throws {
        let folder = sourceFile().deletingLastPathComponent().appending(path: "../../Languages/id.json")
        let words = try Language(code: "id", file: Data(contentsOf: folder)).name(of: command.words)
        #expect(words?.split(separator: " ").contains { $0 == word } == true)
    }

    @Test func `no word means two commands`() {
        let names = ChatCommand.allCases.flatMap(\.names)
        #expect(Set(names).count == names.count)
    }

    /// The core gives the names of skills, so both have the same list.
    @Test func `no new skill gets the name of a command`() throws {
        let root = sourceFile().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let core = try String(contentsOf: root.appending(path: "core/src/skills/mod.rs"), encoding: .utf8)
        let list = try #require(core.firstMatch(of: /RESERVED: \[&str; \d+\] =\s*\[([^\]]*)\]/)).1
        #expect(Set(list.matches(of: /"([a-z]+)"/).map { String($0.1) }) == Set(ChatCommand.allCases.flatMap(\.names)))
    }

    @Test(arguments: ["see a/clear", "https://a.example/clear", "/etc/clear", "/clear now", "1/2"])
    func `a slash inside a word, a path or an address begins no command`(text: String) {
        #expect(Mention(in: text, cursor: text.utf16.count) == nil)
    }
}
