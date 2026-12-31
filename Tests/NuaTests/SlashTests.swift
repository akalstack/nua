import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// The commands of Selancar behind "/" in the input of a chat.
extension AppTests {
    @Suite struct SlashTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private var text: InputTextView { window.stage.input.text }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        /// A chat in a tab of its own, with one answer.
        private func begin(_ answer: String = "The first answer.") async throws -> ChatModel {
            _ = try await shell.center?.open()
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            try await ai.will(.say(answer))
            shell.tab?.input.choose(.ask)
            type("Hello")
            press(#selector(NSResponder.insertNewline(_:)))
            try await until("the answer") { shell.chat?.isRunning == false && shell.chat?.entries.count ?? 0 > 1 }
            return try #require(shell.chat)
        }

        private func type(_ words: String) {
            window.makeFirstResponder(text)
            text.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        private func press(_ key: Selector) { text.doCommand(by: key) }

        /// As a person does it: the word, and Return.
        private func run(_ command: String) async throws {
            type(command)
            press(#selector(NSResponder.insertNewline(_:)))
            try await until("the command") { shell.picker.search.isReady && !text.string.contains(command) }
        }
        private var commands: [ChatCommand] { shell.picker.slash.compactMap(\.command) }
        private func list() async throws {
            type("/")
            try await until("the list") { shell.picker.kind == .skills }
        }

        @Test func `clear begins again in the same tab, and the old chat stays in the tasks`() async throws {
            let old = try await begin(), tab = shell.store.activeID, count = shell.store.tabs.tabs.count
            let asked = try await ai.seen()
            shell.input?.sharedTabs = [try #require(tab)]
            type("Next: ")
            try await run("/clear")
            #expect(shell.store.activeID == tab && shell.store.tabs.tabs.count == count)
            #expect(shell.view == .start && text.string == "Next: " && shell.input?.sharedTabs == [])
            #expect(window.firstResponder === text)
            #expect(shell.chats?.tasks.contains { $0.id == old.id } == true)
            #expect(try await ai.seen() == asked, "nothing of it goes to AI")
            await shell.profile.end()
        }

        @Test func `clear in the full chat of a page keeps the page, and the task goes on`() async throws {
            _ = try await shell.center?.open()
            let tab = shell.store.open(ai.pages.appending(path: "page/1"), from: .keyboard)
            shell.toggleAssistant(from: .keyboard)
            await window.rest()
            try await ai.will(.endless)
            type("Tell me a long story")
            press(#selector(NSResponder.insertNewline(_:)))
            try await until("it works") { shell.chat?.isRunning == true }
            let old = try #require(shell.chat)
            try await run("/full")
            #expect(shell.view == .chat)
            try await run("/new")
            #expect(shell.store.activeID == tab && shell.chat == nil && old.isRunning)
            shell.chats?.stop(old.id)
            await shell.profile.end()
        }

        @Test func `the list has only what makes sense now`() async throws {
            _ = try await begin()
            try await list()
            #expect(commands.contains(.clear) && commands.contains(.copy) && commands.contains(.delete))
            #expect(!commands.contains(.stop) && !commands.contains(.goOn) && !commands.contains(.close))
            #expect(shell.picker.slash.first?.heading == "Commands" && !shell.picker.skills.isEmpty)
            await shell.profile.end()
        }

        @Test func `pasted words never become a command`() async throws {
            _ = try await begin()
            let end = NSRange(location: 0, length: 0)
            #expect(text.shouldChangeText(in: end, replacementString: "/mode"))
            text.replaceCharacters(in: end, with: "/mode")
            text.didChangeText()
            window.makeFirstResponder(text)
            text.setSelectedRange(NSRange(location: 5, length: 0))
            try await until("the search") { shell.picker.lookedFor == "mode" }
            #expect(commands.isEmpty)
            // Not with a letter behind it either.
            text.insertText("l", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await until("the search again") { shell.picker.lookedFor == "model" }
            #expect(commands.isEmpty)
            await shell.profile.end()
        }

        @Test func `the list of the plus has skills only`() async throws {
            _ = try await begin()
            shell.togglePicker(.skills)
            #expect(shell.picker.kind == .skills && commands.isEmpty && !shell.picker.skills.isEmpty)
            await shell.profile.end()
        }

        @Test func `model and mode open their lists, and copy takes the last answer`() async throws {
            _ = try await begin("Copy me.")
            try await run("/mode")
            #expect(shell.picker.kind == .permission)
            shell.closePicker()
            try await run("/model")
            #expect(shell.picker.kind == .providers)
            shell.closePicker()
            let board = Clipboard.board
            Clipboard.board = .withUniqueName()
            defer { Clipboard.board = board }
            try await run("/copy")
            #expect(Clipboard.board.string(forType: .string) == "Copy me.")
            await shell.profile.end()
        }

        @Test func `delete goes at once with Undo, and asks while AI works`() async throws {
            let first = try await begin()
            try await run("/delete")
            #expect(shell.chats?.models[first.id] == nil && shell.asks == nil)
            let second = try await begin()
            try await ai.will(.endless)
            type("More")
            press(#selector(NSResponder.insertNewline(_:)))
            try await until("it works") { second.isRunning }
            try await run("/delete")
            #expect(shell.asks == ChatAsk(what: .delete, chat: second.id) && shell.chats?.models[second.id] != nil)
            shell.asks = nil
            try await run("/stop")
            try await until("it stopped") { !second.isRunning }
            #expect(second.entries.filter(\.isQuestion).count == 2, "a command is no message")
            await shell.profile.end()
        }
    }
}
