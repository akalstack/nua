import AppKit
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// Somebody works on this Mac while the tests run.
    @Suite struct HandsOffTests {
        private var ours: Set<Int> { Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber)) }

        /// Whose window a click would go to, where our windows are.
        private func takesClick(_ window: NSWindow) -> Bool {
            let frame = window.frame
            return [0.1, 0.5, 0.9].contains { part in
                let point = CGPoint(x: frame.minX + frame.width * part, y: frame.minY + frame.height * part)
                return ours.contains(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0))
            }
        }

        @Test func `no window of a test takes a click or lies over another app`() async throws {
            let (_, window) = testWindow()
            let panel = NSPanel(
                contentRect: CGRect(x: 200, y: 300, width: 300, height: 200), styleMask: [.titled, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.orderFrontRegardless()
            let popover = NSPopover()
            popover.contentViewController = NSHostingController(rootView: Text("Low tide").frame(width: 200, height: 80))
            popover.show(relativeTo: CGRect(x: 400, y: 400, width: 10, height: 10), of: window.stage, preferredEdge: .maxY)
            let shown = NSApp.windows.filter(\.isVisible)
            #expect(shown.count >= 3)
            for one in shown {
                #expect(!takesClick(one), "\(type(of: one)) \(one.frame)")
            }
            #expect(window.level < .normal && panel.level < .normal)
            popover.close()
        }

        @Test func `a menu or a panel cannot lift itself over other apps`() {
            let (_, window) = testWindow()
            for level in [NSWindow.Level.popUpMenu, .floating, .screenSaver] {
                window.level = level
                #expect(window.level.rawValue < Int(CGWindowLevelForKey(.desktopWindow)))
            }
        }

        @Test func `what the person copied stays`() {
            // Only the number of the real one, and nothing of what is in it.
            let before = RealClipboard.changes
            #expect(before != nil)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("low tide", forType: .string)
            #expect(NSPasteboard.general.string(forType: .string) == "low tide")
            #expect(NSPasteboard(name: .general).string(forType: .string) == "low tide")
            #expect(RealClipboard.changes == before)
        }

        @Test func `a question with nobody there is refused at once and noted`() {
            let alert = NSAlert()
            alert.messageText = "Drain the harbour?"
            #expect(alert.runModal() == .abort)
            #expect(NSOpenPanel().runModal() == .cancel)
            #expect(HandsOff.takeUnanswered().first == "Drain the harbour?")
        }

        @Test func `a check can answer a question itself`() {
            HandsOff.answer = { _ in .alertFirstButtonReturn }
            defer { HandsOff.answer = { _ in nil } }
            #expect(NSAlert().runModal() == .alertFirstButtonReturn)
            #expect(HandsOff.takeUnanswered().isEmpty)
        }

        @Test func `nothing opens in another app`() async throws {
            let address = "https://tides.example/\(UUID().uuidString)"
            NSWorkspace.shared.open(URL(string: address)!)
            try await until("the note") { HandsOff.opened.contains(address) }
            await #expect(throws: (any Error).self) {
                try await NSWorkspace.shared.open(URL(string: address)!, configuration: NSWorkspace.OpenConfiguration())
            }
        }

        @Test func `the app never gets into the Dock`() {
            NSApp.setActivationPolicy(.regular)
            #expect(NSApp.activationPolicy() != .regular)
        }

        @Test func `a test never comes to the front`() async throws {
            let (_, window) = testWindow()
            NSApp.activate(ignoringOtherApps: true)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            await window.rest()
            #expect(!NSApp.isActive)
            #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid())
        }
    }
}

/// The clipboard of the person, in another process, because in this one nothing leads there any more.
private enum RealClipboard {
    static var changes: String? {
        let ask = Process(), answer = Pipe()
        ask.executableURL = URL(filePath: "/usr/bin/osascript")
        ask.arguments = [
            "-l", "JavaScript", "-e", "ObjC.import('AppKit'); String($.NSPasteboard.generalPasteboard.changeCount)",
        ]
        (ask.standardOutput, ask.standardError) = (answer, FileHandle.nullDevice)
        guard (try? ask.run()) != nil else { return nil }
        let words = String(decoding: answer.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ask.waitUntilExit()
        return words.isEmpty ? nil : words
    }
}
