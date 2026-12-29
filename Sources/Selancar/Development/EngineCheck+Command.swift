import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// `selancar` in a terminal, started as a script starts it.
extension EngineCheck {
    private struct Said {
        let end: Int32
        let out: String
        let notes: String
    }

    @concurrent private nonisolated static func selancar(
        _ script: URL, _ words: [String], from open: URL, stopAfter: Double? = nil
    ) async -> Said {
        let program = Process(), out = Pipe(), notes = Pipe()
        program.executableURL = script
        program.arguments = words
        program.environment = ProcessInfo.processInfo.environment.merging(["SELANCAR_OPEN_DATA": open.path(percentEncoded: false)]
        ) { $1 }
        (program.standardOutput, program.standardError) = (out, notes)
        program.standardInput = FileHandle.nullDevice
        guard (try? program.run()) != nil else { return Said(end: -1, out: "", notes: "did not start") }
        if let stopAfter {
            try? await Task.sleep(for: .seconds(stopAfter))
            program.interrupt()
        }
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        let told = (try? notes.fileHandleForReading.readToEnd()) ?? Data()
        program.waitUntilExit()
        return Said(
            end: program.terminationStatus, out: String(decoding: data, as: UTF8.self),
            notes: String(decoding: told, as: UTF8.self))
    }

    private var leftFolders: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return files.filter { $0.hasPrefix("selancar-command-") }
    }

    func commandWithoutWindow() async {
        guard let access = shell.windows?.terminal else { return check("there is a command", false) }
        let before = Set(leftFolders), front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func address(_ path: String) -> String { pages.appending(path: path).absoluteString }
        func run(_ words: String..., stopAfter: Double? = nil) async -> Said {
            await Self.selancar(access.link, words, from: AppFolders.root, stopAfter: stopAfter)
        }

        check("the command is not there before somebody installs it", !access.isInstalled)
        access.install()
        check("a button puts it into a folder of the person", access.isInstalled, access.problem ?? "")

        let home = await run("text", address("hands/article"))
        check("an address in the home network needs its option", home.end == WebCommand.End.notAllowed.rawValue, home.notes)
        let written = await run("markdown", address("hands/article"), "--local")
        check(
            "a page comes as Markdown, without the menus",
            written.end == 0 && written.out.contains("Why the sea moves") && written.out.contains("](")
                && !written.out.contains("Imprint"),
            written.notes + written.out.prefix(300))
        let gone = await run("text", address("no-such-page"), "--local")
        check(
            "an error of the site has a number of its own", gone.end == WebCommand.End.refused.rawValue,
            "\(gone.end) \(gone.notes)")
        let late = await run("text", address("page/1"), "--local", "--wait-for", ".never", "--timeout", "2")
        check("it does not wait for ever", late.end == WebCommand.End.tooLate.rawValue, "\(late.end) \(late.notes)")
        let test = await run("text", address("hands/wall"), "--local")
        check(
            "a site that tests for people is left to the person", test.end == WebCommand.End.needsPerson.rawValue,
            "\(test.end) \(test.out)")
        let rows = await run(
            "extract", address("hands/article"), "--local", "--csv", "--spec",
            #"{"rows": "main p a", "words": ".", "to": "@href"}"#)
        check(
            "values come by CSS selectors", rows.end == 0 && rows.out.hasPrefix("words,to"),
            "\(rows.end) \(rows.notes)\(rows.out)")
        let stopped = await run("text", address("page/1"), "--local", "--wait-for", ".never", stopAfter: 2)
        check("Control-C ends it", stopped.end == 130, "\(stopped.end)")

        // With the sign-ins of the person.
        await show("cookie")
        await show("cookie")
        let signedIn = self.page.title
        let first = await run("html", address("cookie"), "--local")
        check("without a yes it is nobody", !first.out.contains("<title>\(signedIn)</title>"), first.out)
        let own = await run("html", address("cookie"), "--local", "--my-profile")
        check(
            "an AI that Selancar started does not get in", own.end == WebCommand.End.notAllowed.rawValue,
            "\(own.end) \(own.notes)")

        var asked = 0
        let program = OutsideProgram(
            path: "/tmp/made-up", name: "Made Up", maker: nil, team: nil, identifier: nil, runsOthers: false)
        access.pretended = (
            program,
            { _ in
                asked += 1; return nil
            }
        )
        let no = await run("html", address("cookie"), "--local", "--my-profile")
        check(
            "a no keeps it out", no.end == WebCommand.End.notAllowed.rawValue && !no.out.contains(signedIn),
            "\(no.end) \(no.notes)")
        _ = await run("html", address("cookie"), "--local", "--my-profile")
        check("and is not asked about again at once", asked == 1, "\(asked)")
        let other = OutsideProgram(path: "/tmp/other", name: "Other", maker: nil, team: nil, identifier: nil, runsOthers: false)
        let id = shell.space.profile.id
        access.pretended = (
            other,
            { _ in
                asked += 1; return id
            }
        )
        let tabs = shell.store.tabs.tabs.count
        let yes = await run("html", address("cookie"), "--local", "--my-profile")
        check(
            "a yes shows it the page as the person sees it", yes.end == 0 && yes.out.contains("<title>\(signedIn)</title>"),
            "\(yes.end) \(yes.notes)\(yes.out)")
        _ = await run("text", address("cookie"), "--local", "--my-profile")
        check("and stays, without a new question", asked == 2 && access.allowed.map(\.name) == ["Other"], "\(asked)")
        check("no tab comes of it", shell.store.tabs.tabs.count == tabs)
        if let known = access.allowed.first { access.forget(known) }
        access.pretended = (other, { _ in nil })
        let after = await run("text", address("cookie"), "--local", "--my-profile")
        check("until it is removed in Settings", after.end == WebCommand.End.notAllowed.rawValue, "\(after.end)")
        access.pretended = nil

        let door = CommandWire.door(in: AppFolders.root) ?? ""
        check(
            "the door is only for this user",
            (try? FileManager.default.attributesOfItem(atPath: door)[.posixPermissions]) as? Int == 0o600)
        access.remove()
        check(
            "removing it leaves nothing",
            !access.isInstalled && !FileManager.default.fileExists(atPath: door)
                && (try? FileManager.default.destinationOfSymbolicLink(atPath: access.link.path)) == nil)
        let left = Set(leftFolders).subtracting(before)
        check("no profile stays behind", left.isEmpty, left.joined(separator: " "))
        check("it never came to the front", NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
    }

    /// Lets a command in that somebody starts beside this check in a real terminal: `--parts door`, by name only.
    func doorForCommands() async {
        guard LaunchOptions.value(after: "--parts")?.contains("door") == true, let access = shell.windows?.terminal else {
            return
        }
        let id = shell.space.profile.id
        access.pretended = (nil, { _ in id })
        access.install()
        print("door at \(AppFolders.root.path(percentEncoded: false))")
        fflush(stdout)
        let program = await wait(60) { !access.allowed.isEmpty }
        await pause(3)
        check("a program was let in", program, access.allowed.map { "\($0.name) \($0.path)" }.joined())
        access.remove()
    }
}
