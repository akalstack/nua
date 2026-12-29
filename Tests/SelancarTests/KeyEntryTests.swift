import Foundation
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

/// What a person is told where they paste a key.
@Suite struct KeyEntryTests {
    private func gitHub() throws -> KeyAsk {
        let file = sourceFile().deletingLastPathComponent().appending(path: "../../gallery/gallery.json").standardized
        let list = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let items = try #require(list["items"] as? [[String: Any]])
        let entry = try #require(items.first { $0["id"] as? String == "github" })
        let key = try #require(entry["key"] as? [String: Any]), ways = try #require(key["ways"] as? [[String: String]])
        return KeyAsk(
            service: "GitHub", isToken: key["word"] as? String == "token", next: key["next"] as? String ?? "",
            ways: ways.map { KeyWay(title: $0["title"] ?? "", may: $0["may"] ?? "", address: $0["address"] ?? "") })
    }

    /// The names are those of GitHub's own documentation. A permission it does not know is left out without a word.
    @Test func `the first page of GitHub asks for no more than our skills use`() throws {
        let ask = try gitHub()
        #expect(ask.prompt == "Paste your GitHub token" && ask.need == "Needs a GitHub token")
        func permissions(_ way: KeyWay) -> [String: String] {
            let items = URLComponents(string: way.address)?.queryItems ?? []
            let found = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            #expect((found["name"] ?? "").count <= 40 && Int(found["expires_in"] ?? "") == 90)
            return found.filter { !["name", "description", "expires_in"].contains($0.key) }
        }
        #expect(
            permissions(ask.ways[0]) == ["contents": "read", "issues": "write", "pull_requests": "write", "statuses": "read"])
        #expect(permissions(ask.ways[1]).values.allSatisfy { $0 == "read" })
        #expect(ask.ways[2].address == "https://github.com/settings/tokens/new?description=Selancar&scopes=repo")
    }

    @Test(arguments: KeyAsk.services.map(\.0))
    func `a service that answers only with a key has a page to get one`(_ name: String) throws {
        let service = try #require(KeyAsk.services.first { $0.0 == name })
        let ask = try #require(KeyAsk(address: " \(service.1)/ "))
        #expect(ask.service == name && ask.ways.map(\.address) == [service.2])
    }

    @Test(arguments: ["http://127.0.0.1:11434", "", "localhost:1234", "https://api.openai.com.example/v1"])
    func `an app on this Mac or an unknown address asks for none`(_ address: String) {
        #expect(KeyAsk(address: address) == nil)
    }
}
