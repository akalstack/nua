import AppKit
import SelancarAI
import SelancarCore
import SelancarWebKit
import Testing

@testable import Selancar

/// The person turns AI off and on again. Every chat is still there with its words, and AI's tabs are still its own.
extension AppTests {
    @Suite struct AIOffAndOnTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private var store: BrowserStore { shell.store }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        private func words(_ id: ChatID?) -> String {
            guard let id, let model = shell.chats?.models[id] else { return "" }
            return model.entries.compactMap {
                switch $0.content {
                case .answer(let text): text
                default: nil
                }
            }.joined(separator: "\n")
        }

        /// The chat with these words in its title.
        private func chat(_ title: String) -> ChatModel? { shell.chats?.models.values.first { $0.title == title } }

        private func turn(quickly: Bool) async throws {
            shell.ai.set(.none)
            if !quickly { await shell.profile.closing?.value }
            #expect(shell.chats == nil)
            shell.ai.set(.all)
            try await until("the chats") { shell.chats?.core?.hasLoaded == true }
        }

        enum Kind: String, CaseIterable { case finished, working, waiting, tabs }

        @Test(arguments: Kind.allCases, [false, true])
        func `every chat opens after AI was off and on`(_ kind: Kind, _ quickly: Bool) async throws {
            let mine = store.open(ai.pages.appending(path: "page/1"), from: .keyboard)
            try await until("the page") { store.models[mine]?.page?.engine.state.isLoading == false }
            let page = PretendAI.Step.call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString])
            switch kind {
            case .finished: try await ai.will(.say("Here are my words."))
            case .working: try await ai.will(.say("Here are my words."), .endless)
            case .waiting:
                try await ai.will(.call("ask_person", ["question": "Which one?", "options": ["A", "B"]]), .say("No."))
            case .tabs: try await ai.will(page, .say("Here are my words."))
            }
            shell.toggleAssistant(from: .keyboard)
            shell.ask("Task \(kind.rawValue)")
            let title = "Task \(kind.rawValue)"
            try await until("the answer") {
                kind == .waiting ? chat(title)?.state == .needsAnswer : chat(title)?.isRunning == false
            }
            if kind == .working {
                shell.ask("And more")
                try await until("more words") { chat(title)?.isRunning == true && words(chat(title)?.id).count > 30 }
            }
            try await turn(quickly: quickly)
            let id = try #require(chat(title)?.id)
            shell.openList(from: .pointer)
            shell.openTask(id, from: .pointer)
            try await until("its words") { chat(title)?.entries.isEmpty == false }
            #expect(shell.chatID == id)
            if kind != .waiting { #expect(words(id).contains("Here are my words.")) }
            #expect(chat(title)?.isRunning == false)
            // An empty tab, and the person's page.
            #expect(store.tabs.tabs.count == 2 && store.tabs[mine] != nil, "\(store.tabs.tabs.map(\.title))")
            #expect(store.tabs.aside.allSatisfy { shell.chats?.owners[$0.id] == id })
            if kind == .tabs { #expect(store.tabs.aside.count == 1) }
            if kind == .working { #expect(chat(title)?.entries.last?.offers == [.goOn]) }
            await shell.profile.end()
        }

        // MARK: AI's tabs

        /// A chat that opened a page, beside a page of the person.
        private func task(_ title: String) async throws -> (chat: ChatModel, page: TabID) {
            if store.tabs.tabs.allSatisfy({ $0.url == nil }) {
                let mine = store.open(ai.pages.appending(path: "page/1"), from: .keyboard)
                try await until("the page") { store.models[mine]?.page?.engine.state.isLoading == false }
            }
            let page = ai.pages.appending(path: "page/2").absoluteString
            try await ai.will(.call("open_page", ["url": page]), .say("Here are my words."))
            if !shell.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
            shell.ask(title)
            try await until("the answer") { chat(title)?.isRunning == false }
            let chat = try #require(chat(title))
            return (chat, try #require(shell.chats?.openedTabs(of: chat.id).first))
        }

        @Test func `with AI off its tabs wait out of sight, and Show puts them into the list`() async throws {
            let (_, page) = try await task("Look at it")
            let before = store.tabs.tabs
            shell.ai.set(.none)
            #expect(store.tabs.tabs == before && store.tabs.aside.map(\.id) == [page])
            #expect(shell.notice?.text == "1 page of AI waits until AI is on again")
            await shell.profile.closing?.value
            shell.notice?.action?.run()
            #expect(store.tabs.tabs.map(\.id).contains(page) && store.tabs.aside.isEmpty)
            await shell.profile.end()
        }

        @Test func `a tab in view when AI goes off is the person's`() async throws {
            let (_, page) = try await task("Look at it")
            shell.showPage(ofTask: page, from: .keyboard)
            shell.ai.set(.none)
            #expect(store.tabs.activeID == page && store.tabs.aside.isEmpty && store.tabs.tabs.map(\.id).contains(page))
            await shell.profile.closing?.value
            await shell.profile.end()
        }

        @Test func `a deleted chat takes its tabs along, and one Undo brings back both`() async throws {
            let (chat, page) = try await task("Look at it")
            shell.deleteChat(chat.id)
            #expect(shell.chats?.recentChats.isEmpty == true)
            try await until("the tab closes") { store.tabs.aside.isEmpty }
            #expect(!store.tabs.tabs.map(\.id).contains(page))
            shell.notice?.action?.run()
            try await until("its words") { words(chat.id).contains("Here are my words.") }
            #expect(store.tabs.aside.map(\.id) == [page] && shell.chats?.owners[page] == chat.id)
            shell.closeNotice()
            // Then for good, also when AI ends before anybody waited.
            shell.deleteChat(chat.id)
            try await turn(quickly: false)
            #expect(shell.chats?.recentChats.isEmpty == true && store.tabs.aside.isEmpty)
            await shell.profile.end()
        }

        @Test func `pages of a chat that is gone are one entry, and none is in the list`() async throws {
            let (chat, page) = try await task("Look at it")
            let core = try #require(shell.chats?.core?.core(chat.id)), before = store.tabs.tabs
            shell.ai.set(.none)
            await shell.profile.closing?.value
            let home = try #require(shell.profile.shared?.home.folder)
            let folders = FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
            // A copy of each picture of a replay has the same name.
            let own = try #require(folders?.first { $0.pathComponents.suffix(2) == ["chats", core] })
            try FileManager.default.removeItem(at: own)
            shell.ai.set(.all)
            try await until("the entry", sees: { shell.chats?.recentChats.map(\.title) ?? [] }) {
                shell.chats?.recentChats.map(\.title) == ["From AI"]
            }
            #expect(store.tabs.tabs == before)
            #expect(shell.chats?.openedTabs(of: .fromAI) == [page])
            store.arrange { $0.keep([page]) }
            shell.chats?.tabsChanged()
            #expect(shell.chats?.recentChats.isEmpty == true, "without pages there is no entry")
            await shell.profile.end()
        }

        @Test func `a chat that cannot be read says why, and opens once it can`() async throws {
            let (chat, _) = try await task("Look at it")
            let core = try #require(shell.chats?.core?.core(chat.id))
            shell.ai.set(.none)
            await shell.profile.closing?.value
            let home = try #require(shell.profile.shared?.home.folder)
            let files = FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
            let file = try #require(files?.first { $0.lastPathComponent == "chat.json" && $0.path.contains(core) })
            let whole = try Data(contentsOf: file), broken = Data("{ half of".utf8)
            try broken.write(to: file)
            shell.ai.set(.all)
            try await until("the chats") { shell.chats?.core?.hasLoaded == true }
            let id = try #require(self.chat("Look at it")?.id)
            shell.openTask(id, from: .pointer)
            try await until("the reason") { self.chat("Look at it")?.entries.last?.offers == [.tryAgain] }
            #expect(try Data(contentsOf: file) == broken, "nobody writes over it")
            try whole.write(to: file)
            shell.chats?.core?.tryAgain(id)
            try await until("its words") { words(id).contains("Here are my words.") }
            await shell.profile.end()
        }

        // MARK: Two profiles, as many people have

        enum Begun: String, CaseIterable { case besidePage, onNewTab }

        /// AI is off and on for all profiles at once, and they share one core.
        @Test(arguments: Begun.allCases, [false, true])
        func `every chat of two profiles opens from everywhere`(_ begun: Begun, _ quickly: Bool) async throws {
            await shell.profile.end()
            let center = WindowCenter()
            center.motion.override(.reduced)
            center.aiHome = .temporary(api: ai.api)
            await center.start()
            center.ai.set(.all)
            let shells = [center.windows[0].shell, center.open(center.addProfile("Work")).shell]
            var titles: [[String]] = []
            for (number, shell) in shells.enumerated() {
                var own: [String] = []
                for turn in 0..<3 {
                    if begun == .besidePage {
                        shell.store.open(ai.pages.appending(path: "page/\(turn)"), from: .keyboard)
                        try await until("the page") { shell.store.activePage?.engine.state.isLoading == false }
                        if !shell.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
                    } else {
                        shell.store.openNewTab(from: .keyboard)
                    }
                    let page = ai.pages.appending(path: "page/\(turn + 5)").absoluteString
                    try await ai.will(.call("open_page", ["url": page]), .say("Words of \(number) \(turn)."))
                    shell.ask("Task \(number) \(turn)\nLook at \(page)")
                    own.append("Task \(number) \(turn)")
                    try await until("the answer") {
                        shell.chats?.recentChats.first { $0.title == own.last }?.isRunning == false
                    }
                }
                titles.append(own)
            }
            center.ai.set(.none)
            if !quickly { for shell in shells { await shell.profile.closing?.value } }
            center.ai.set(.all)
            for shell in shells { try await until("the chats") { shell.chats?.core?.hasLoaded == true } }
            for (number, shell) in shells.enumerated() {
                #expect(shell.chats?.core?.hasLoaded == true)
                for place in ["page", "new tab", "chat"] {
                    for (turn, title) in titles[number].enumerated() {
                        switch place {
                        case "page":
                            let page = shell.store.tabs.tabs.first { $0.url != nil }
                            shell.store.select(try #require(page?.id), from: .keyboard)
                        case "new tab": shell.store.openNewTab(from: .keyboard)
                        default: break
                        }
                        shell.openList(from: .pointer)
                        let chat = try #require(shell.chats?.recentChats.first { $0.title == title }, "\(place) \(title)")
                        shell.openChat(chat.id, from: .pointer)
                        try await until("the words of \(title) from the \(place)") {
                            shell.shownChat?.id == chat.id && !shell.isListOpen || shell.view != .page && shell.chatID == chat.id
                        }
                        try await until("the words of \(title) from the \(place)") {
                            chat.entries.contains { $0.content == .answer("Words of \(number) \(turn).") }
                        }
                    }
                }
            }
            await center.prepareToQuit()
            for open in center.windows {
                open.window.orderOut(nil)
                open.shell.shutDown()
            }
            for name in ["profiles.json", "session.json"] {
                try? FileManager.default.removeItem(at: AppFolders.root.appending(path: name))
            }
        }
    }
}
