import Foundation
import Testing

@testable import SelancarCore

/// Tabs AI opens for a task lie beside the list and never in it, until the person wants to have them.
struct TaskTabTests {
    var list = TabList()

    private var titles: String { list.tabs.map(\.title).joined() }
    private var asideTitles: String { list.aside.map(\.title).joined() }

    private mutating func open(_ titles: String) -> [TabID] { titles.map { list.open(url: nil, title: String($0)) } }
    private mutating func work(_ titles: String, for task: String = "one", from opener: TabID? = nil) -> [TabID] {
        titles.map {
            list.open(url: URL(string: "https://\($0).test"), title: String($0), opener: opener, task: task, activate: false)
        }
    }

    @Test mutating func `the list stays the same while tasks open ten tabs`() {
        let own = open("abc")
        list.group([own[0], own[1]])
        let before = list.outline()
        let first = work("vwxyz", from: own[1]), second = work("12345", for: "two")
        #expect(list.outline() == before && titles == "abc" && list.activeID == own[2])
        #expect(list.tabs(ofTask: "one") == first && list.tabs(ofTask: "two") == second)
        #expect(list[first[0]]?.task == "one" && list.all.count == 13)
        // The keyboard goes through the person's tabs only.
        list.selectNeighbor(offset: 1)
        #expect(list.activeID == own[0])
        list.select(shortcut: 9)
        #expect(list.activeID == own[2])
    }

    @Test mutating func `closing the page of a task leads back to the person's own tab`() {
        let own = open("abc"), pages = work("xy")
        list.select(own[1])
        list.select(pages[0])
        #expect(list.activeID == pages[0] && list.lastOwn == own[1])
        list.close(pages[0])
        #expect(list.activeID == own[1] && asideTitles == "y")
        #expect(list.reopen() == [pages[0]])
        #expect(titles == "abc" && list[pages[0]]?.task == "one", "it comes back into its task")
    }

    @Test mutating func `the next tab after the page of a task is the person's`() {
        let own = open("ab"), pages = work("x")
        list.select(pages[0])
        list.selectNeighbor(offset: 1)
        #expect(list.activeID == own[1])
    }

    @Test mutating func `a kept tab comes beside the one it was opened from`() {
        let own = open("abc"), pages = work("xy", from: open("d")[0]), more = work("z", from: own[0])
        list.keep([more[0], pages[0]])
        #expect(titles == "azbcdx" && asideTitles == "y")
        #expect(list[more[0]]?.task == nil)
    }

    @Test mutating func `every way into the list makes a tab the person's own`() throws {
        let own = open("ab"), pages = work("vwxyz")
        list.move([pages[0]], to: TabSlot(.list, 0))
        list.setPinned(true, pages[1])
        list.group([own[1], pages[2]])
        #expect(titles == "wvabx" && asideTitles == "yz")
        list.split([own[0]], .left, of: pages[3])
        #expect(asideTitles == "z" && list.split(of: own[0])?.panes == [own[0], pages[3]])
        #expect(list.tabs.allSatisfy { $0.task == nil })
        // Two pages of one task side by side stay with it.
        let more = work("u")
        list.openSideBySide([pages[4], more[0]])
        #expect(asideTitles == "zu")
    }

    @Test mutating func `undoing a drag gives back the order, also when a task opened something meanwhile`() {
        let own = open("abc")
        let before = list
        list.move([own[2]], to: TabSlot(.list, 0))
        _ = work("x")
        list.arrange(like: before)
        #expect(titles == "abc" && asideTitles == "x")
    }

    @Test mutating func `without AI every tab of a task is in the list, together under its name`() {
        _ = open("a")
        _ = work("xy")
        _ = work("z", for: "two")
        list.keepAll(where: { $0 == "one" }) { "Chat \($0)" }
        #expect(titles == "axy" && list.groups.map(\.name) == ["Chat one"] && asideTitles == "z")
        list.keepAll { $0 }
        #expect(titles == "axyz" && list.groups.count == 1 && list.aside.isEmpty)
    }

    @Test mutating func `they are saved, and an older file says that it knows no tasks`() throws {
        let own = open("ab")
        _ = work("x")
        let data = try JSONEncoder().encode(list)
        let back = try JSONDecoder().decode(TabList.self, from: data)
        #expect(back.aside.map(\.title) == ["x"] && back.tabs.map(\.title) == ["a", "b"] && !back.isFromBeforeTasks)
        // As version 1 wrote it.
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["aside"] = nil
        var old = try JSONDecoder().decode(TabList.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.isFromBeforeTasks && old.aside.isEmpty)
        // Not moved yet, it still says so after another start.
        old = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(old))
        #expect(old.isFromBeforeTasks)
        old.setAside([own[1]], for: "one")
        old.didMoveTasks()
        old = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(old))
        #expect(!old.isFromBeforeTasks && old.tabs(ofTask: "one") == [own[1]])
    }

    @Test mutating func `a tab of a task never grows old, so it is not in Earlier when the person keeps it`() {
        _ = open("a")
        let pages = work("xy")
        list.sweep(olderThan: 60, now: .now.addingTimeInterval(1000))
        list.keep([pages[0]])
        #expect(list[pages[0]]?.isEarlier == false && list.outline().tabs.contains(pages[0]))
    }

    @Test mutating func `a window that holds only tabs of tasks is saved too`() {
        let own = open("a")
        _ = work("x")
        let saved = list.saved(drafts: [:])
        #expect(saved.tabs.isEmpty && saved.all.count == 1 && list[own[0]] != nil)
        let session = SavedSession(windows: [SavedWindow(profile: ProfileList().first.id, tabs: saved)])
        #expect(session.start(.lastTabs).windows.count == 1)
        #expect(session.start(.newTab).windows.isEmpty)
    }

    @Test mutating func `a task that moves to another window takes its tabs along as they are`() {
        _ = open("a")
        let pages = work("xy")
        var other = TabList()
        other.open(url: nil, title: "o")
        other.take(pages.compactMap { list[$0] }, activates: false, keepsTasks: true)
        #expect(other.tabs.map(\.title) == ["o"] && other.tabs(ofTask: "one") == pages)
        // One the person moved is theirs.
        var third = TabList()
        third.take([list[pages[0]]!])
        #expect(third.tabs.map(\.title) == ["x"] && third.aside.isEmpty)
    }

    @Test mutating func `tabs of tasks sleep like any other`() {
        _ = open("a")
        let pages = work("x")
        let later = Date.now.addingTimeInterval(7200)
        #expect(SleepPlan.tabs(in: list, loaded: Set(pages), saving: .balanced, now: later) == [pages])
    }
}

/// Until 2026-12-29 tabs of tasks got into the list when AI was turned off, and from there into Earlier.
@Suite struct LeakedTabTests {
    private var list = TabList()
    private let end = Date(timeIntervalSince1970: 1_000_000)

    private mutating func open(_ names: String, group: String? = nil) -> [TabID] {
        let ids = names.map { list.open(url: URL(string: "https://\($0).example"), title: String($0), at: end) }
        if let group { list.group(ids, name: group) }
        return ids
    }

    private func leaked(_ ids: [TabID], title: String = "Summarize my open pull requests") -> [TabID] {
        list.leaked(opened: Set(ids), title: title, before: end)
    }

    @Test mutating func `a group with the name of its chat goes back, also from Earlier`() {
        let pages = open("ab", group: "Summarize my open")
        _ = open("m")
        #expect(leaked(pages) == pages)
        list.sweep(olderThan: 60, now: end.addingTimeInterval(100))
        #expect(list[pages[0]]?.isEarlier == true && leaked(pages) == pages)
        list.setAside(pages, for: "one")
        #expect(list.tabs(ofTask: "one") == pages && list.tabs.map(\.title) == ["m"])
        #expect(list.aside.allSatisfy { !$0.isEarlier } && list.groups.isEmpty)
    }

    @Test mutating func `what the person looked at, pinned or moved stays theirs`() {
        let pages = open("abcd", group: "Summarize my open")
        _ = open("m")
        list.select(pages[0], at: end.addingTimeInterval(500))
        list.select(pages[3], at: end.addingTimeInterval(600))
        list.setPinned(true, [pages[1]])
        #expect(leaked(pages) == [pages[2]])
    }

    @Test mutating func `what is not clear stays`() {
        let pages = open("ab", group: "Work")
        #expect(leaked(pages).isEmpty, "the person gave it a name")
        let more = open("cd", group: "Summarize my open")
        _ = open("m")
        #expect(leaked([more[0]]).isEmpty, "one of the person's is among them")
        let alone = open("e")
        _ = open("n")
        #expect(leaked(alone).isEmpty, "Keep as Tab leaves one like this too")
    }

    @Test func `it is looked for once in each file`() throws {
        var old = TabList()
        old.open(url: URL(string: "https://a.example"))
        #expect(!old.mayHaveLeaked)
        var file = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        file["tasksStay"] = nil
        old = try JSONDecoder().decode(TabList.self, from: JSONSerialization.data(withJSONObject: file))
        #expect(old.mayHaveLeaked)
        old = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(old))
        #expect(old.mayHaveLeaked, "nobody looked yet")
        old.didMoveTasks()
        old = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(old))
        #expect(!old.mayHaveLeaked)
    }
}
