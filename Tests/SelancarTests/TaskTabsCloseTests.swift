import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// Tabs AI opened close by themselves a day after their task was last used, and two pages lie side by side only after a click.
extension AppTests {
    @Suite struct TaskTabsCloseTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let folder: URL
        private var store: BrowserStore { shell.store }
        private var chats: ChatController { shell.chats! }
        private let mine: TabID
        private let start = Date.now
        private func after(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600 + 60) }

        init() {
            folder = FileManager.default.temporaryDirectory.appending(path: "closing-\(UUID())", directoryHint: .isDirectory)
            (shell, window) = testWindow(folder: folder)
            shell.ai.set(.all)
            AccessibilityTree.listen()
            mine = shell.store.open(URL(string: "https://mine.example/")!, from: .keyboard)
        }

        /// A chat with the pages AI opened for it.
        private func task(_ title: String, pages: Int = 1, running: Bool = false) -> (chat: ChatID, pages: [TabID]) {
            var chat = Chat(question: title, at: start)
            if !running { chat.finish(at: start) }
            chats.put(chat)
            let tabs = (0..<pages).map { number in
                let url = URL(string: "https://\(title.lowercased())\(number).example/")!
                let tab = store.open(url, activate: false, task: chats.task(of: chat.id), from: .pointer)
                chats.attach(tab, to: chat.id)
                return tab
            }
            return (chat.id, tabs)
        }

        private func page(_ id: TabID) throws -> BlankPage {
            try #require(store.models[id]?.page?.engine as? BlankPage)
        }

        private func finish() async {
            await shell.profile.end()
            try? FileManager.default.removeItem(at: folder)
        }

        // MARK: Closing by itself

        @Test func `a day after its task was used a tab closes without a word, and the chat still lists it`() async throws {
            let (chat, pages) = task("Alder", pages: 2)
            await chats.closeUnused(hours: 24, now: after(23))
            #expect(chats.openedTabs(of: chat) == pages)
            await chats.closeUnused(hours: 0, now: after(9_000))
            #expect(chats.openedTabs(of: chat) == pages, "never is never")

            await chats.closeUnused(hours: 24, now: after(24))
            #expect(chats.openedTabs(of: chat).isEmpty && store.tabs.aside.isEmpty)
            #expect(shell.notice == nil && store.tabs.tabs.allSatisfy { $0.id == mine || $0.url == nil })
            #expect(
                chats.closedPages(of: chat).map(\.url.absoluteString) == ["https://alder0.example/", "https://alder1.example/"])
            #expect(!store.reopen(Set(pages)), "they are no tabs the person closed")

            // A click opens one again in the same task, and the other stays listed.
            let first = try #require(chats.closedPages(of: chat).first)
            shell.reopen(first, of: chat, from: .keyboard)
            #expect(store.tabs[try #require(store.activeID)]?.url == first.url)
            #expect(chats.openedTabs(of: chat) == [store.activeID] && chats.closedPages(of: chat).count == 1)
            store.select(mine, from: .keyboard)
            shell.reopenClosedPages(of: chat, from: .keyboard)
            #expect(chats.openedTabs(of: chat).count == 2 && chats.closedPages(of: chat).isEmpty && store.activeID == mine)
            await finish()
        }

        enum Kept: CaseIterable {
            case works, waits, marked, inView, beside, playing, recording, unsent, message, shared
        }

        @Test(arguments: Kept.allCases)
        func `what somebody still needs stays in its task`(_ kind: Kept) async throws {
            let isBusy = kind == .works || kind == .waits
            let (chat, pages) = task("Alder", running: isBusy)
            let (other, _) = task("Birch")
            let id = pages[0]
            switch kind {
            case .works: break
            case .waits:
                var asks = try #require(chats.book[chat])
                asks.request(ChatRequest(.question, "Which one?", options: ["A", "B"]), at: start)
                chats.put(asks)
            case .marked: chats.setMarks([id: .paused], of: chat)
            case .inView: shell.showPage(ofTask: id, from: .keyboard)
            case .beside: shell.openBesideMyPage(id, from: .keyboard)
            case .playing: try page(id).activityNow.isPlayingMedia = true
            case .recording: try page(id).activityNow.isCapturing = true
            case .unsent: try page(id).activityNow.hasUnsentText = true
            case .message:
                shell.openTask(chat, from: .keyboard)
                shell.input?.text = "And then"
            case .shared: store.models[mine]?.input.sharedTabs = [id]
            }
            await chats.closeUnused(hours: 24, now: after(100))
            #expect(store.tabs[id]?.task == chats.task(of: chat), "it stays, and stays AI's")
            #expect(chats.closedPages(of: chat).isEmpty)
            #expect(chats.openedTabs(of: other).isEmpty, "the others go")
            await finish()
        }

        @Test func `its pages sleep a few minutes after the task, also set aside, and not while it works`() async throws {
            let (_, done) = task("Alder"), (_, working) = task("Birch", running: true)
            await chats.sleepUnused(in: store, .balanced, now: start.addingTimeInterval(4 * 60))
            #expect(store.models[done[0]]?.page != nil)
            await chats.sleepUnused(in: store, .off, now: start.addingTimeInterval(6 * 60))
            #expect(store.models[done[0]]?.page != nil, "tabs never sleep, as the person chose")
            await chats.sleepUnused(in: store, .balanced, now: start.addingTimeInterval(6 * 60))
            #expect(store.models[done[0]]?.page == nil && store.tabs[done[0]] != nil)
            #expect(store.models[working[0]]?.page != nil && store.models[mine]?.page != nil)
            await finish()
        }

        @Test func `a tab the person kept is theirs and never closes`() async throws {
            let (_, pages) = task("Alder", pages: 2)
            chats.keepTabs([pages[0]], from: .keyboard)
            await chats.closeUnused(hours: 24, now: after(100))
            #expect(store.tabs.tabs.map(\.id).contains(pages[0]) && store.tabs[pages[1]] == nil)
            await finish()
        }

        @Test func `after some days closed they go at the start, without loading a page`() async throws {
            let (chat, pages) = task("Alder", pages: 2)
            let words = try #require(chats.book[chat]), saved = SavedWindow(profile: Profile.ID(), tabs: store.tabs)
            await shell.profile.end()

            let (next, _) = testWindow(folder: folder)
            next.store.restore(saved, states: [:])
            next.ai.set(.all)
            let chats = try #require(next.chats)
            chats.put(words)
            chats.takeTabs(in: next)
            #expect(chats.openedTabs(of: chat) == pages && pages.allSatisfy { next.store.models[$0]?.page == nil })
            await chats.closeUnused(hours: 24, now: after(72))
            #expect(next.store.tabs.aside.isEmpty && chats.closedPages(of: chat).map(\.id) == pages)
            await next.space.flush()

            // And the next start still knows what they were, until the chat goes.
            let again = ClosedPageList(file: folder.appending(path: "closedpages.json"))
            await again.keep { _ in true }
            #expect(again.pages.tasks[chats.task(of: chat)]?.count == 2)
            if let gone = chats.delete(chat) { chats.finish(gone) }
            #expect(next.space.closedPages.pages.tasks.isEmpty)
            await next.profile.end()
            await finish()
        }

        @Test func `the button closes them at once, and Undo takes them off the list of closed ones`() async throws {
            let (chat, pages) = task("Alder", pages: 2)
            shell.closeOpenedTabs(pages, from: .keyboard)
            #expect(chats.openedTabs(of: chat).isEmpty && chats.closedPages(of: chat).count == 2)
            try #require(shell.notice?.action).run()
            #expect(Set(chats.openedTabs(of: chat)) == Set(pages) && chats.closedPages(of: chat).isEmpty)
            await finish()
        }

        // MARK: Side by side

        private func pair(_ pages: [TabID]) throws -> PagePair {
            let all = try pages.map { id in
                let tab = try #require(store.tabs[id])
                return ClosedPages.Page(id: id, url: try #require(tab.url), title: "Name \(tab.title)")
            }
            return PagePair(all[0], all[1])
        }

        @Test func `the offer moves nothing before the click, and one Undo takes it back`() async throws {
            window.setContentSize(CGSize(width: 1600, height: 900))
            let (chat, pages) = task("Alder", pages: 2)
            shell.openTask(chat, from: .keyboard)
            let pair = try pair(pages), before = store.tabs
            #expect(shell.canOpenSideBySide(pair) && !shell.isInSplit)

            shell.openSideBySide(pair, of: chat, from: .keyboard)
            #expect(shell.split?.panes == pages && shell.chatID == chat && shell.hasPanel, "the chat is still beside them")
            #expect(pages.allSatisfy { store.tabs[$0]?.task == chats.task(of: chat) }, "they are still AI's")
            #expect(!shell.canOpenSideBySide(pair), "once is enough")
            await chats.closeUnused(hours: 24, now: after(100))
            #expect(store.tabs[pages[1]] != nil, "in view, so it does not close")

            try #require(shell.notice?.action).run()
            #expect(store.activeID == mine && !shell.isInSplit && store.tabs.outline() == before.outline())
            #expect(store.tabs.split(of: pages[0]) == nil && chats.openedTabs(of: chat).count == 2)
            await finish()
        }

        @Test func `beside a page of the person the other one stays AI's`() async throws {
            window.setContentSize(CGSize(width: 1600, height: 900))
            let (chat, pages) = task("Alder")
            let before = store.tabs.outline()
            shell.openSideBySide(try pair([mine, pages[0]]), of: chat, from: .keyboard)
            #expect(shell.split?.panes == [mine, pages[0]] && store.tabs.isGuest(pages[0]) && store.activeID == mine)
            try #require(shell.notice?.action).run()
            #expect(store.tabs.outline() == before && store.tabs.aside.map(\.id) == pages)
            await finish()
        }

        @Test func `a page that was closed meanwhile is opened again by the click`() async throws {
            window.setContentSize(CGSize(width: 1600, height: 900))
            let (chat, pages) = task("Alder", pages: 2)
            let pair = try pair(pages)
            shell.closeOpenedTabs([pages[1]], from: .keyboard)
            #expect(shell.canOpenSideBySide(pair))
            shell.openSideBySide(pair, of: chat, from: .keyboard)
            let shown = try #require(shell.split?.panes)
            #expect(shown.map { store.tabs[$0]?.url } == [pair.left.url, pair.right.url])
            #expect(chats.closedPages(of: chat).isEmpty && chats.openedTabs(of: chat).count == 2)
            await finish()
        }

        @Test func `there is no offer in a window that is too narrow`() async throws {
            let (_, pages) = task("Alder", pages: 2)
            let pair = try pair(pages)
            #expect(shell.canOpenSideBySide(pair))
            window.setContentSize(CGSize(width: 480, height: 600))
            window.layoutIfNeeded()
            #expect(!shell.canOpenSideBySide(pair))
            await finish()
        }

        @Test func `the button has the browser's names, and does not come while the person types`() async throws {
            window.setContentSize(CGSize(width: 1600, height: 900))
            let (id, pages) = task("Alder", pages: 2)
            let words = [ChatEntry(id: 1, content: .question("Alder")), ChatEntry(id: 2, content: .answer("Both fit."))]
            func put(_ entries: [ChatEntry]) {
                chats.put(Chat(id: id, title: "Alder", entries: entries, startedAt: start, updatedAt: start))
            }
            put(words)
            shell.openTask(id, from: .keyboard)
            shell.input?.text = "wait"
            put(words + [ChatEntry(id: 3, content: .beside(try pair(pages)))])
            func button() async -> NSObject? {
                guard let view = window.stage.chat else { return nil }
                return await AccessibilityTree.settled(view).items.first { $0.name == "Open side by side: Blank and Blank" }?
                    .object
            }
            #expect(await button() == nil)
            shell.input?.text = ""
            try await until("the button") { await button() != nil }
            shell.input?.text = "more"
            #expect(await button() != nil, "it does not go away under the pointer")
            await finish()
        }
    }
}
