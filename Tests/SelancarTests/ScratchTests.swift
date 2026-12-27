import Foundation
import Testing

@testable import Selancar

/// No test may ever read or write what the person has. These only compare paths, so they are safe even when they fail.
extension AppTests {
    @Suite struct ScratchTests {
        // As a test creates it: before anybody asked for a scratch folder.
        private let folder = AppFolders.root
        private let aiHome = LaunchOptions.aiHome
        private let store = Preferences.store

        @Test func `a test never sees the folder, the AI or the choices of the person, whatever it does first`() {
            #expect(folder.path.hasPrefix(FileManager.default.temporaryDirectory.path), "\(folder.path)")
            #expect(aiHome == nil)
            #expect(store !== UserDefaults.standard)
        }

        @Test func `a test begins with choices of its own, and the one before cannot reach them`() {
            Preferences.useScratch()
            let before = Preferences.store
            before.set(["chat"], forKey: "ai")
            Preferences.useScratch()
            #expect(Preferences.store.object(forKey: "ai") == nil)
            before.set(["browsing"], forKey: "ai")
            #expect(Preferences.store.object(forKey: "ai") == nil, "what comes late goes to the old ones")
        }

        @Test func `a test begins without the profiles and windows of the one before`() throws {
            Preferences.useScratch()
            let files = ["profiles.json", "session.json", "chrome.json"].map { AppFolders.root.appending(path: $0) }
            for file in files { try Data("{}".utf8).write(to: file) }
            Preferences.useScratch()
            #expect(files.filter { FileManager.default.fileExists(atPath: $0.path) }.isEmpty)
        }
    }
}
