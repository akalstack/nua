import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// The heading over the open tabs in the sidebar: it folds the list, and Clear closes what nobody uses.
extension AppTests {
    @Suite struct TabsHeadingTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var list: NSView { window.stage.tabs }

        init() {
            (shell, window) = testWindow()
            AccessibilityTree.listen()
        }

        @discardableResult private func open(_ count: Int) -> [TabID] {
            (0..<count).map { store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
        }

        private func page(_ id: TabID) throws -> BlankPage { try #require(store.models[id]?.page?.engine as? BlankPage) }

        private func button(_ name: String, with value: String = "") async throws -> AccessibilityTree.Item {
            let tree = await AccessibilityTree.settled(list)
            return try #require(
                tree.items.first { $0.role == "Button" && $0.name == name && $0.value.hasSuffix(value) },
                "\(name) in \(tree.description)")
        }

        private func press(_ item: AccessibilityTree.Item) {
            _ = item.object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        }

        private func isThere(_ name: String) async -> Bool {
            await AccessibilityTree.settled(list).names("Button").contains(name)
        }

        /// From the top left of the window.
        private func place(_ item: AccessibilityTree.Item) -> CGPoint {
            let frame = window.convertFromScreen(item.frame)
            return CGPoint(x: frame.midX, y: window.contentView!.bounds.height - frame.midY)
        }

        private func key(_ characters: String) { list.keyDown(with: AIOffTests.press(characters, [])) }

        // MARK: Folding

        @Test func `the heading folds the list to the tab in view, and opens it again`() async throws {
            let ids = open(3), all = store.outline.rows
            #expect(store.outline.rowIDs.contains(.heading) && store.outline.rowIDs.contains(.newTab))
            press(try await button("Tabs", with: "open"))
            #expect(store.outline.rowIDs == [.heading, .unit(ids[2])])
            #expect(
                try await button("New Tab").frame.height < VerticalTabArrangement(width: 200).rowHeight,
                "the plus in the heading, and not the row")
            store.select(ids[0], from: .keyboard)
            #expect(store.outline.rowIDs == [.heading, .unit(ids[0])])
            press(try await button("Tabs", with: "folded"))
            #expect(store.outline.rows == all)
        }

        @Test func `the plus of a folded list opens a tab, which then is the one that shows`() async throws {
            open(2)
            shell.perform(.foldTabs, from: .keyboard)
            press(try await button("New Tab"))
            let id = try #require(store.activeID)
            #expect(store.tabs[id]?.url == nil && store.outline.rowIDs == [.heading, .unit(id)])
        }

        @Test func `the arrow keys reach the heading, and Return, left and right fold and open it`() throws {
            open(3)
            shell.focusTabs()
            store.selection.point(at: .heading)
            #expect(shell.cursorDescription == "Tabs, open")
            key("\r")
            #expect(store.isListFolded && store.selection.cursor == .heading)
            key(String(UnicodeScalar(NSRightArrowFunctionKey)!))
            #expect(!store.isListFolded)
            key(String(UnicodeScalar(NSLeftArrowFunctionKey)!))
            #expect(store.isListFolded)
        }

        @Test func `the ring goes to the heading when its row folds away`() throws {
            let ids = open(3)
            shell.focusTabs()
            store.selection.point(at: .unit(ids[0]))
            shell.perform(.foldTabs, from: .keyboard)
            #expect(store.selection.cursor == .heading)
        }

        @Test func `a group gets its name in an open list`() {
            open(2)
            shell.perform(.foldTabs, from: .keyboard)
            shell.perform(.groupTabs, from: .keyboard)
            #expect(store.renamedGroup != nil && !store.isListFolded)
        }

        @Test func `tabs on top have no heading and are never folded, and Clear is still a command`() async throws {
            open(3)
            shell.perform(.foldTabs, from: .keyboard)
            shell.look.set(TabLayout.horizontal)
            #expect(!store.outline.rowIDs.contains(.heading) && store.outline.units.count == store.tabs.tabs.count)
            #expect(!shell.isAvailable(.foldTabs) && shell.isAvailable(.clearTabs))
            #expect(await !isThere("Tabs"))
        }

        // MARK: What shows

        private func picture() throws -> [SIMD4<Float>] { try #require(Film.now(of: window)?.pictures.first).squares }

        @Test func `nothing moves when the pointer comes, and the buttons are there before it`() async throws {
            open(3)
            let before = await AccessibilityTree.settled(list)
            let clear = try await button("Clear Tabs"), calm = try picture()
            let pointer = RealPointer(in: window)
            await pointer.move(to: place(clear))
            try await until("the word") {
                (try? picture()).map { zip($0, calm).contains { Film.difference($0, $1) > 0.02 } } == true
            }
            let after = await AccessibilityTree.settled(list)
            #expect(after.items.map(\.frame) == before.items.map(\.frame))
        }

        @Test func `there is no Clear when there is nothing to close`() async throws {
            open(1)
            store.close(store.tabs.tabs.filter { $0.id != store.activeID }.map(\.id), from: .keyboard)
            #expect(await !isThere("Clear Tabs"))
            #expect(!shell.isAvailable(.clearTabs))
        }

        // MARK: Clear

        @Test func `Clear closes what nobody uses, and one Undo brings all of it back`() async throws {
            let ids = open(8)
            // The empty tab of a new window was never used, so it has nothing to bring back.
            store.close(store.tabs.tabs.filter { $0.url == nil }.map(\.id), from: .keyboard)
            store.setPinned(true, [ids[0]], from: .keyboard)
            store.arrange { $0.group([ids[1], ids[2]], name: "Trip") }
            store.arrange { $0.group([ids[3], ids[4]], name: "Work") }
            try page(ids[4]).activityNow.hasUnsentText = true
            try page(ids[5]).activityNow.isPlayingMedia = true
            try page(ids[6]).activityNow.isCapturing = true
            let before = store.outline, order = store.tabs.tabs.map(\.id)
            press(try await button("Clear Tabs"))
            try await until("the notice") { shell.notice != nil }
            let left = store.tabs.tabs.map(\.id)
            #expect(left == [ids[0], ids[4], ids[5], ids[6], ids[7]])
            #expect(shell.notice?.text.hasSuffix("3 are still in use") == true, "\(shell.notice?.text ?? "")")
            try #require(shell.notice?.action).run()
            #expect(store.tabs.tabs.map(\.id) == order && store.outline == before)
            #expect(store.activeID == ids[7])
        }

        @Test func `Clear Earlier closes what waits there, and one Undo brings all of it back there`() async throws {
            let ids = open(6)
            store.close(store.tabs.tabs.filter { $0.url == nil }.map(\.id), from: .keyboard)
            store.arrange { $0.group([ids[0], ids[1]], name: "Trip") }
            #expect(!shell.isAvailable(.clearEarlier))
            // The window looks at its tabs once by itself.
            await window.rest()
            await store.sweep(hours: 72, now: .now.addingTimeInterval(4 * 86_400))
            // It began to play after it had been moved there.
            try page(ids[3]).activityNow.isPlayingMedia = true
            store.toggleEarlier(from: .keyboard)
            let new = store.open(URL(string: "https://new.example/")!, from: .keyboard)
            let before = store.outline, order = store.tabs.tabs.map(\.id)
            press(try await button("Clear Earlier"))
            try await until("the notice") { shell.notice != nil }
            #expect(Set(store.tabs.tabs.map(\.id)) == [ids[3], ids[5], new])
            #expect(shell.notice?.text.hasSuffix("1 is still in use") == true, "\(shell.notice?.text ?? "")")
            try #require(shell.notice?.action).run()
            #expect(store.tabs.tabs.map(\.id) == order && store.outline == before)
            #expect(store.tabs.tabs.filter(\.isEarlier).map(\.id) == Array(ids[0...4]))
            // The other Clear leaves them alone.
            await shell.clearTabs(from: .keyboard)
            #expect(store.tabs.tabs.count(where: \.isEarlier) == 5)
        }

        @Test func `12 hours can be chosen, and what was saved in days is still read`() {
            let store = Preferences.store
            defer { ["earlierDays", "earlierHours"].forEach(store.removeObject) }
            store.removeObject(forKey: "earlierHours")
            #expect(LookSettings().earlierHours == 72)
            for (days, hours) in [(7, 168), (0, 0), (1, 24)] {
                store.set(days, forKey: "earlierDays")
                #expect(LookSettings().earlierHours == hours)
            }
            LookSettings().setEarlierHours(12)
            #expect(LookSettings().earlierHours == 12)
            #expect(LookSettings.earlierChoices.map(LookSettings.after).prefix(2) == ["After 12 hours", "After 1 day"])
        }

        @Test func `Clear leaves tabs with words for AI and tabs that are part of a question`() async throws {
            let ids = open(4)
            try #require(store.models[ids[0]]).input.text = "Which of these is "
            shell.askAbout([ids[1]])
            await shell.clearTabs(from: .keyboard)
            #expect(store.tabs[ids[0]] != nil && store.tabs[ids[3]] != nil)
            #expect(shell.isShared(ids[1]) == (store.tabs[ids[1]] != nil))
            #expect(store.tabs[ids[2]] == nil)
        }

        @Test func `a tab stays while its file still comes, and can go afterwards`() async throws {
            let ids = open(3), file = KeptDownload("tides.dmg")
            store.page(try page(ids[0]), didStart: file)
            file.tell(.running, received: 40)
            await shell.clearTabs(from: .keyboard)
            #expect(store.tabs[ids[0]] != nil && store.tabs[ids[1]] == nil)
            file.tell(.done, received: 100)
            await shell.clearTabs(from: .keyboard)
            #expect(store.tabs[ids[0]] == nil)
        }

        @Test func `a page that does not answer keeps its tab, and nobody waits long for it`() async throws {
            let silent = SilentEngine(), (shell, window) = testWindow(engine: silent)
            defer { window.orderOut(nil) }
            for name in ["a", "b", "c"] { shell.store.open(URL(string: "https://\(name).example/")!, from: .keyboard) }
            let start = ContinuousClock.now
            await shell.clearTabs(from: .keyboard)
            #expect(ContinuousClock.now - start < .seconds(10))
            #expect(shell.store.tabs.tabs.count { $0.url != nil } == 3)
            silent.pages.forEach { $0.answer?.resume() }
        }

        @Test func `someone who goes to another tab while the pages are asked keeps that one`() async throws {
            let ids = open(3)
            let clearing = Task { await shell.clearTabs(from: .keyboard) }
            store.select(ids[0], from: .keyboard)
            await clearing.value
            #expect(store.activeID == ids[0] && store.tabs[ids[0]] != nil && store.tabs[ids[1]] == nil)
        }
    }
}

/// Its pages hang: whoever asks what they do hears nothing.
private final class SilentPage: BlankPage {
    var answer: CheckedContinuation<Void, Never>?
    override func activity() async -> PageActivity {
        await withCheckedContinuation { answer = $0 }
        return PageActivity()
    }
}

private final class SilentEngine: BrowserEngine {
    private(set) var pages: [SilentPage] = []
    func makePage() -> any PageEngine {
        pages.append(SilentPage())
        return pages[pages.count - 1]
    }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
    func reach(ofSite site: String) async -> String? { nil }
}
