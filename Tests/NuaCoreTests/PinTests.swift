import Foundation
import Testing
@testable import SelancarCore

struct PinTests {
    var list = TabList()

    private func page(_ name: String) throws -> URL { try #require(URL(string: "https://\(name).example/")) }

    /// The last one is in view.
    private mutating func open(_ names: String...) throws -> [TabID] {
        var ids: [TabID] = []
        for name in names { ids.append(list.open(url: try page(name), title: name)) }
        return ids
    }

    @Test mutating func `a closed pinned tab keeps its place and the address it was pinned with`() throws {
        let ids = try open("mail", "news", "work")
        list.setPinned(true, [ids[0], ids[1]])
        list.update(ids[0], url: try page("article"), title: "Article")
        list.close([ids[0]], keepsPins: true)
        let tab = try #require(list[ids[0]])
        #expect(list.pinned.map(\.id) == [ids[0], ids[1]] && tab.isClosed)
        #expect(try tab.url == page("mail") && tab.title.isEmpty)
        list.close([ids[0]], keepsPins: true)
        #expect(list[ids[0]]?.isPinned == true)
        list.select(ids[0])
        #expect(list[ids[0]]?.isClosed == false)
    }

    @Test mutating func `after a pinned tab comes the one used last`() throws {
        let ids = try open("mail", "a", "b", "c")
        list.setPinned(true, ids[0])
        list.select(ids[1], at: .now.addingTimeInterval(1))
        list.select(ids[0], at: .now.addingTimeInterval(2))
        list.close([ids[0]], keepsPins: true)
        #expect(list.activeID == ids[1])
    }

    @Test mutating func `closing a tab never opens a closed pinned one`() throws {
        let ids = try open("mail", "a")
        list.setPinned(true, ids[0])
        list.close([ids[0]], keepsPins: true)
        list.close(ids[1])
        #expect(list.activeID == nil && list[ids[0]]?.isClosed == true)
    }

    @Test mutating func `a page side by side closes alone, and the other one stays in view`() throws {
        let ids = try open("mail", "news", "a")
        list.setPinned(true, [ids[0], ids[1]])
        list.openSideBySide([ids[0], ids[1]])
        list.select(ids[0])
        list.close([ids[0]], keepsPins: true)
        #expect(list.activeID == ids[1] && list.split(of: ids[1]) == nil && list.pinned.count == 2)
    }

    @Test mutating func `reopening brings back the page that was closed`() throws {
        let ids = try open("mail", "a")
        list.setPinned(true, ids[0])
        list.update(ids[0], url: try page("article"), title: "Article")
        list.close([ids[0]], keepsPins: true)
        #expect(list.reopen() == [ids[0]] && list.activeID == ids[0])
        #expect(try list[ids[0]]?.url == page("article") && list[ids[0]]?.home == page("mail"))
        list.close([ids[0]], keepsPins: true)
        list.select(ids[0])
        #expect(!list.canReopen, "a click opened it already")
    }

    @Test mutating func `unpinning forgets the address, and its undo knows it again`() throws {
        let ids = try open("mail", "a")
        list.setPinned(true, ids[0])
        list.update(ids[0], url: try page("article"), title: "Article")
        let before = list
        list.setPinned(false, ids[0])
        #expect(list[ids[0]]?.home == nil)
        list.goBack(to: before)
        #expect(try list[ids[0]]?.home == page("mail"))
    }

    @Test mutating func `a pinned tab moves to another window as it is`() throws {
        let ids = try open("mail", "a")
        list.setPinned(true, ids[0])
        list.close([ids[0]], keepsPins: true)
        var other = TabList()
        other.open(url: try page("other"))
        other.take([try #require(list[ids[0]])], activates: false)
        #expect(try other[ids[0]]?.home == page("mail") && other[ids[0]]?.isClosed == true)
    }

    @Test mutating func `closed pinned tabs survive a restart`() throws {
        let ids = try open("mail", "a")
        list.setPinned(true, ids[0])
        list.close([ids[0]], keepsPins: true)
        let copy = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(list))
        #expect(copy.tabs == list.tabs && !copy.isFromBeforePins)
    }

    @Test mutating func `pinned tabs and Apps of an older version become the same`() throws {
        let ids = try open("mail", "news", "a")
        list.setPinned(true, [ids[0], ids[1]])
        list.update(ids[0], url: try page("article"), title: "Article")
        // Only an App had an address to go back to, and nothing said that pinned tabs stay.
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(list)) as? [String: Any])
        file["pinsStay"] = nil
        var tree = try #require(file["tree"] as? [String: Any])
        var units = try #require(tree["pinned"] as? [[String: Any]])
        var tabs = try #require(units[1]["tabs"] as? [[String: Any]])
        tabs[0]["home"] = nil
        units[1]["tabs"] = tabs
        tree["pinned"] = units
        file["tree"] = tree
        let old = try JSONDecoder().decode(TabList.self, from: JSONSerialization.data(withJSONObject: file))
        #expect(try old.isFromBeforePins && old.pinned.map(\.home) == [page("mail"), page("news")])
        #expect(try old.pinned.map(\.url) == [page("article"), page("news")] && !old.pinned.contains(where: \.isClosed))
    }

    @Test func `the file from before stays beside the new one`() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SavedFile<[String]>(folder.appending(path: "session.json"), delay: 0)
        file.save(["old"])
        await file.flush()
        await file.keepCopy("copy.json")
        file.save(["new"])
        await file.flush()
        await file.keepCopy("copy.json")
        let copy = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "copy.json")))
        #expect(copy == ["old"])
    }
}
