import Foundation
import SelancarAI
import Testing

@testable import Selancar

/// The command `nua`: its link, and who may use it with the person's sign-ins.
@MainActor
struct TerminalAccessTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "terminal-\(UUID().uuidString)")
    private let files = FileManager.default

    private func script() throws -> URL {
        let folder = home.appending(path: "Selancar.app/Contents/Resources/Command")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = folder.appending(path: "nua")
        for script in [script, folder.appending(path: "selancar")] {
            try Data("#!/bin/sh\n".utf8).write(to: script)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        }
        return script
    }

    @Test func `installing makes a link, and removing takes only that away`() throws {
        defer { try? files.removeItem(at: home) }
        let script = try script(), access = TerminalAccess(home: home, script: script)
        #expect(!access.isInstalled)
        access.install()
        #expect(access.isInstalled && access.problem == nil)
        #expect(try files.destinationOfSymbolicLink(atPath: access.link.path) == script.path)
        access.remove()
        #expect(!access.isInstalled && files.fileExists(atPath: script.path) && files.fileExists(atPath: access.folder.path))
    }

    @Test func `a program of somebody else with this name stays`() throws {
        defer { try? files.removeItem(at: home) }
        let access = TerminalAccess(home: home, script: try script())
        try files.createDirectory(at: access.folder, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: access.link)
        access.install()
        #expect(!access.isInstalled && access.problem != nil)
        access.remove()
        #expect(try String(contentsOf: access.link, encoding: .utf8) == "mine")
    }

    @Test func `a link to a Selancar that lay elsewhere is put right`() throws {
        defer { try? files.removeItem(at: home) }
        let access = TerminalAccess(home: home, script: try script())
        try files.createDirectory(at: access.folder, withIntermediateDirectories: true)
        try files.createSymbolicLink(
            atPath: access.link.path, withDestinationPath: "/Volumes/Old/Selancar.app/Contents/Resources/Command/nua")
        access.look()
        #expect(!access.isInstalled)
        access.install()
        #expect(access.isInstalled)
    }

    @Test func `who had the command with its old name has both after the update, and removing takes both away`() throws {
        defer { try? files.removeItem(at: home) }
        let script = try script(), old = script.deletingLastPathComponent().appending(path: "selancar")
        let folder = home.appending(path: ".local/bin")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: folder.appending(path: "selancar").path, withDestinationPath: old.path)
        let access = TerminalAccess(home: home, script: script)
        #expect(access.isInstalled)
        #expect(try files.destinationOfSymbolicLink(atPath: access.link.path) == script.path)
        #expect(try files.destinationOfSymbolicLink(atPath: access.oldLink.path) == old.path)
        access.remove()
        #expect(try files.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    // MARK: Who asks

    private func program(_ path: String) -> OutsideProgram {
        OutsideProgram(path: path, name: path, maker: nil, team: nil, identifier: nil, runsOthers: false)
    }

    /// 10 is the command, and each number above it was started by the next.
    private func who(_ above: [String], command: String = "/Nua", own: pid_t = 99) -> CommandCaller.Found {
        CommandCaller.who(
            command: program(command), of: 10, isOurs: { $0.path == "/Nua" }, own: own,
            program: { above.indices.contains(Int($0) - 11) ? program(above[Int($0) - 11]) : nil },
            parent: { Int($0) - 10 < above.count ? $0 + 1 : 1 })
    }

    @Test func `the program behind the shells is meant`() {
        #expect(who(["/bin/zsh", "/usr/bin/login", "/Applications/Terminal"]) == .program(program("/Applications/Terminal")))
        #expect(who(["/bin/sh", "/opt/agent", "/Applications/Terminal"]) == .program(program("/opt/agent")))
    }

    @Test func `who cannot be told apart does not get in`() {
        #expect(who([]) == .unknown)
        #expect(who(["/bin/zsh"]) == .unknown)
        #expect(who(["/Applications/Terminal"], command: "/tmp/other") == .unknown)
    }

    @Test func `what Selancar started itself does not get in this way`() {
        #expect(who(["/bin/sh", "/opt/agent", "/Nua"], own: 13) == .ours)
    }
}
