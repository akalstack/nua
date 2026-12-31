import Foundation
import Testing

@testable import SelancarCore

/// When the tabs AI opened are old enough to close, and what is still known of them after that.
struct TaskTabAgeTests {
    private let noon = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let day: TimeInterval = 86_400

    private func tab(_ task: String?, used: Date) -> BrowserTab {
        var tab = BrowserTab(id: TabID(), url: URL(string: "https://a.test"), title: "a")
        (tab.task, tab.lastUsed) = (task, used)
        return tab
    }

    @Test func `a task is unused a day after its chat and all its pages were`() {
        let old = noon.addingTimeInterval(-3 * day)
        let tabs = [tab("one", used: old), tab("one", used: old), tab("two", used: old), tab(nil, used: old)]
        func unused(at now: Date, _ used: [String: Date]) -> [TabID] {
            TaskTabAge.unused(tabs, for: day, now: now) { used[$0] }
        }
        // A message counts for both of its pages, and a task that works is not known here.
        #expect(unused(at: noon.addingTimeInterval(day - 1), ["one": noon]).isEmpty)
        #expect(Set(unused(at: noon.addingTimeInterval(day), ["one": noon])) == Set(tabs.prefix(2).map(\.id)))
        #expect(unused(at: noon.addingTimeInterval(9 * day), ["one": noon, "two": old]).count == 3)
    }

    @Test func `a look at one of its pages keeps all of them`() {
        let old = noon.addingTimeInterval(-3 * day)
        let tabs = [tab("one", used: old), tab("one", used: noon)]
        #expect(TaskTabAge.unused(tabs, for: day, now: noon.addingTimeInterval(60)) { _ in old }.isEmpty)
    }

    @Test func `a tab that is put back into its task counts from then`() throws {
        var list = TabList()
        let id = list.open(url: URL(string: "https://a.test"), title: "a", activate: false, at: noon.addingTimeInterval(-9 * day))
        list.setAside([id], for: "one", at: noon)
        #expect(list[id]?.lastUsed == noon && list.tabs(ofTask: "one") == [id])
    }

    private func page(_ name: String, id: TabID = TabID()) throws -> ClosedPages.Page {
        ClosedPages.Page(id: id, url: try #require(URL(string: "https://\(name).test")), title: name)
    }

    @Test func `closed pages stay with their task, the newest fifty of them`() throws {
        var closed = ClosedPages()
        let first = try page("first")
        closed.add([first], of: "one")
        closed.add(try (0..<49).map { try page("p\($0)") }, of: "one")
        #expect(closed.tasks["one"]?.first == first)
        closed.add([try page("last")], of: "one")
        #expect(closed.tasks["one"]?.count == 50 && closed.tasks["one"]?.first?.title == "p0")
        // Closed, brought back and closed again it is one page.
        let again = try page("again", id: first.id)
        closed.add([first], of: "two")
        closed.add([again], of: "two")
        #expect(closed.tasks["two"] == [again])
        closed.remove(first.id, of: "two")
        #expect(closed.tasks["two"] == nil)
    }

    @Test func `what was closed before the file was read is not lost`() throws {
        var saved = ClosedPages(), now = ClosedPages()
        let old = try page("old"), new = try page("new"), other = try page("other")
        saved.add([old], of: "one")
        saved.add([other], of: "gone")
        now.add([new], of: "one")
        now.merge(try JSONDecoder().decode(ClosedPages.self, from: JSONEncoder().encode(saved)))
        #expect(now.tasks == ["one": [old, new], "gone": [other]])
        now.keep { $0 == "one" }
        #expect(now.tasks == ["one": [old, new]])
    }

    @Test func `two pages of a task that lie side by side come apart again`() {
        var list = TabList()
        let mine = list.open(url: URL(string: "https://mine.test"), title: "mine")
        let pages = ["a", "b"].map { list.open(url: URL(string: "https://\($0).test"), title: $0, task: "one", activate: false) }
        let made = list.openSideBySide(pages)
        #expect(made && list.split(of: pages[0])?.panes == pages && list.tabs.map(\.id) == [mine])
        list.takeOut(pages[1])
        #expect(list.split(of: pages[0]) == nil && list.tabs(ofTask: "one") == pages && list.tabs.map(\.id) == [mine])
    }
}
