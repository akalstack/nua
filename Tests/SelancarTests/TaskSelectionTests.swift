import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Several tasks chosen with Shift, Command and the keys, and deleted together.
extension AppTests {
    @Suite struct TaskSelectionTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var chats: ChatController { shell.chats! }
        private var search: TaskSearch { shell.taskSearch }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
        }

        /// From the top of the list: the ones that work, then the past ones.
        private func begin(running: Int = 0, past: Int) -> [ChatID] {
            for index in 0..<running + past {
                let time = Date(timeIntervalSinceReferenceDate: 1000 - Double(index))
                var chat = Chat(question: "Task \(index)", at: time)
                if index >= running { chat.finish(failure: nil, at: time) }
                chats.put(chat)
            }
            shell.openList(from: .keyboard)
            return shell.taskBoard.items.map(\.id)
        }

        private func press(_ characters: String, _ keys: NSEvent.ModifierFlags = []) {
            window.sendEvent(AIOffTests.press(characters, keys))
        }
        private let up = "\u{F700}", down = "\u{F701}", backspace = "\u{7F}", escape = "\u{1B}"

        @Test func `shift takes a range across the groups, and no chat opens`() async {
            let ids = begin(running: 2, past: 4), chat = shell.chatID
            shell.pressTask(ids[1], .command)
            shell.pressTask(ids[4], .shift)
            #expect(search.chosen.ids == Set(ids[1...4]))
            shell.pressTask(ids[0], .shift)
            #expect(search.chosen.ids == Set(ids[0...1]), "the start stays")
            shell.pressTask(ids[5], .command)
            #expect(shell.chosenTasks.map(\.id) == [ids[0], ids[1], ids[5]])
            #expect(shell.isListOpen && shell.chatID == chat)
            shell.pressTask(ids[3], [])
            #expect(search.chosen.isEmpty, "a plain click ends it")
            await shell.profile.end()
        }

        @Test func `the keys choose, choose all and end it`() async {
            let ids = begin(past: 4)
            shell.pressTask(ids[1], .command)
            #expect(window.firstResponder is TaskListSurface)
            press(down, .shift)
            press(down, .shift)
            #expect(search.chosen.ids == Set(ids[1...3]))
            press(up, .shift)
            #expect(search.chosen.ids == Set(ids[1...2]))
            NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: window.firstResponder, from: nil)
            #expect(search.chosen.ids == Set(ids))
            press(escape)
            #expect(search.chosen.isEmpty && shell.isListOpen)
            press(up)
            #expect(search.selection == ids[1], "without Shift they only go on")
            await shell.profile.end()
        }

        @Test func `with a search only what is found is chosen and deleted`() async throws {
            let ids = begin(past: 12)
            shell.pressTask(ids[0], .command)
            shell.pressTask(ids[11], .shift)
            shell.searchTasks()
            search.query = "Task 1"
            search.followNow()
            // Task 1, 10 and 11.
            try await until("what is not seen is not chosen") { search.chosen.ids == [ids[1], ids[10], ids[11]] }
            shell.askToDelete(shell.chosenTasks)
            #expect(Set(chats.tasks.map(\.id)) == Set(ids).subtracting([ids[1], ids[10], ids[11]]))
            await shell.profile.end()
        }

        @Test func `several go with one key and come back with one Undo`() async throws {
            let ids = begin(past: 5)
            shell.pressTask(ids[1], .command)
            shell.pressTask(ids[3], .shift)
            press(backspace)
            #expect(search.asked.isEmpty && shell.taskBoard.items.map(\.id) == [ids[0], ids[4]])
            #expect(search.chosen.isEmpty)
            #expect(shell.undoRemoval())
            try await until("all are back in their places") { shell.taskBoard.items.map(\.id) == ids }
            await shell.profile.end()
        }

        @Test func `when one of them works it is asked once for all`() async {
            let ids = begin(running: 1, past: 3)
            shell.pressTask(ids[0], .command)
            shell.pressTask(ids[2], .shift)
            press(backspace)
            #expect(search.asked == Array(ids[0...2]) && chats.tasks.count == 4, "nothing is gone before the answer")
            shell.deleteTasks(search.asked)
            #expect(search.asked.isEmpty && chats.tasks.map(\.id) == [ids[3]])
            await shell.profile.end()
        }
    }
}
