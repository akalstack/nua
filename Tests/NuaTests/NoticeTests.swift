import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// The line at the bottom of the page, and what can be undone in it.
    @Suite struct NoticeTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() {
            (shell, window) = testWindow()
            shell.noticeTimer.isVoiceOverOn = { false }
        }

        @Test func `it goes when its time is over, and stays under the pointer`() async throws {
            var ahead = 0.0
            shell.noticeTimer.now = { ProcessInfo.processInfo.systemUptime + ahead }
            shell.notify(Notice(text: "Closed 3 tabs", action: ("Undo", {})))
            shell.holdNotice(.pointer, true)
            ahead = 60
            await window.rest()
            #expect(shell.notice != nil)
            shell.holdNotice(.pointer, false)
            #expect(shell.notice != nil, "two seconds are left")
            // The clock of the test jumps to the end of them.
            ahead = 120
            shell.holdNotice(.keyboard, true)
            shell.holdNotice(.keyboard, false)
            try await until("it goes", seconds: 4) { shell.notice == nil }
        }

        @Test func `closing one about something that runs does not bring it back, and the end is said`() {
            let running = Notice(text: "“Skip” is running", kind: "macro", length: .untilOver)
            shell.notify(running)
            shell.closeNoticeByHand()
            shell.notify(running)
            #expect(shell.notice == nil)
            shell.notify(Notice(text: "“Skip” is done", kind: "macro"))
            #expect(shell.notice?.text == "“Skip” is done")
            // The next run is told again.
            shell.notify(running)
            #expect(shell.notice?.length == .untilOver)
            shell.closeNotice(ofKind: "macro")
            #expect(shell.notice == nil)
        }

        @Test func `a removal is final once nobody can undo it, and only once`() {
            var said: [String] = []
            func remove(_ name: String) {
                shell.offerUndo("Deleted \(name)", undo: { said.append("\(name) back") }, finish: { said.append("\(name) gone") })
            }
            remove("a")
            remove("b")
            #expect(said == ["a gone"])
            #expect(shell.undoRemoval() && !shell.undoRemoval())
            #expect(said == ["a gone", "b back"] && shell.notice == nil)
            remove("c")
            shell.notify(Notice(text: "Copied"))
            #expect(said.last == "c gone" && !shell.undoRemoval())
            remove("d")
            shell.answerNotice { shell.notice?.action?.run() }
            #expect(said.last == "d back" && shell.notice == nil)
            remove("e")
            shell.shutDown()
            #expect(said.last == "e gone")
        }

        @Test(arguments: [0.0, 1.0]) func `only what can be pressed or lasts has a cross`(_ actions: Double) {
            let notice = Notice(text: "Copied", action: actions > 0 ? ("Undo", {}) : nil)
            #expect(notice.canBeClosed == (actions > 0))
            #expect(Notice(text: "Held back", length: .important).canBeClosed)
        }
    }
}
