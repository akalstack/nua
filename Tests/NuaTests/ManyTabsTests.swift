import AppKit
import Observation
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// Some people keep hundreds of tabs. What they do most has to stay quick for them too.
    @Suite struct ManyTabsTests {
        /// What this process has done so far, in instructions: the same on a Mac that is busy with something else.
        /// 0 where the processor does not tell, as on the Macs of GitHub.
        private func work() -> UInt64 {
            var usage = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
            }
            return usage.ri_instructions
        }

        /// The work of going from one tab to the other, opening one and closing it, with this many in the list.
        private func work(with count: Int) async throws -> Double {
            let (shell, window) = testWindow()
            defer { window.close() }
            let store = shell.store
            for number in 0..<count {
                store.addSleeping(
                    try #require(URL(string: "https://site\(number).example/")), title: "Site \(number)", isPinned: false)
            }
            func round() {
                for number in [1, 2] {
                    store.select(shortcut: number)
                    window.contentView?.layoutSubtreeIfNeeded()
                }
                store.close(store.openNewTab(from: .keyboard), from: .keyboard)
                window.contentView?.layoutSubtreeIfNeeded()
            }
            round()
            await window.rest()
            let before = work()
            for _ in 0..<5 { round() }
            return Double(work() - before)
        }

        /// It may grow with the list, but not with the list times itself: every tab looking through all others.
        @Test func `ten times the tabs are not much more than ten times the work`() async throws {
            let few = try await work(with: 60), many = try await work(with: 600)
            guard few > 0 else { return }
            #expect(many < few * 14, "\(many / few) times the work")
        }

        /// Otherwise a page that changes its title would draw everything again that only asks what is in view.
        @Test func `who asks whether a page is in view does not hear of every title`() throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            let store = shell.store
            let ids = try (0..<3).map { store.open(try #require(URL(string: "https://site\($0).example/")), from: .keyboard) }
            nonisolated(unsafe) var isTold = false
            func watch() -> [Bool] {
                isTold = false
                return withObservationTracking {
                    ids.map(store.isInView)
                } onChange: {
                    isTold = true
                }
            }
            #expect(watch() == [false, false, true])
            store.addSleeping(try #require(URL(string: "https://more.example/")), title: "More", isPinned: false)
            #expect(!isTold)
            store.select(ids[0], from: .keyboard)
            #expect(isTold && watch() == [true, false, false])
            shell.openSideBySide([ids[0], ids[1]], from: .keyboard)
            #expect(isTold && watch() == [true, true, false])
        }
    }
}
