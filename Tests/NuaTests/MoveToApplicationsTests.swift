import Foundation
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    @Suite struct MoveToApplicationsTests {
        @Test func `it lies whole in Applications without the mark of the download, and the old one is in the Trash`() throws {
            let files = FileManager.default, folder = files.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? files.removeItem(at: folder) }
            let home = folder.appending(path: "home"), there = folder.appending(path: "Applications/Selancar.app")
            func make(_ app: URL, _ words: String) throws {
                let inside = app.appending(path: "Contents/MacOS")
                try files.createDirectory(at: inside, withIntermediateDirectories: true)
                try Data(words.utf8).write(to: inside.appending(path: "Selancar"))
            }
            let app = home.appending(path: "Downloads/Selancar.app"), program = "Contents/MacOS/Selancar"
            try make(app, "new")
            try make(there, "old")
            for file in [app, app.appending(path: program)] { setxattr(file.path, "com.apple.quarantine", "0083", 4, 0, 0) }
            let moving = try #require(
                MovingIn(
                    app: app, home: home, isReadOnly: false, version: "2", installed: ["Selancar.app": "1"],
                    applications: there.deletingLastPathComponent()))
            var trashed: [URL] = []
            try MoveToApplications.move(moving) {
                trashed.append($0)
                try files.removeItem(at: $0)
            }
            #expect(try String(contentsOf: there.appending(path: program), encoding: .utf8) == "new")
            for file in [there, there.appending(path: program)] {
                #expect(getxattr(file.path, "com.apple.quarantine", nil, 0, 0, 0) == -1, "macOS would run it from a copy again")
            }
            #expect(trashed.map(\.path) == [there.path, app.path])
            #expect(try files.contentsOfDirectory(atPath: there.deletingLastPathComponent().path) == ["Selancar.app"])
        }
    }
}
