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

        await lists(access.link, address)
        await serve(access.link)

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

    private func lists(_ script: URL, _ address: (String) -> String) async {
        let file = FileManager.default.temporaryDirectory.appending(path: "selancar-list-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let lines = [address("page/1"), address("private/1"), address("page/2"), "file:///etc/passwd"]
        try? Data(lines.joined(separator: "\n").utf8).write(to: file)
        let start = CACurrentMediaTime()
        let said = await Self.selancar(script, ["text", "--list", file.path, "--local", "--pause", "1.5"], from: AppFolders.root)
        let found = said.out.split(separator: "\n").compactMap {
            try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
        }
        check("a list gives one line for each page", found.count == 3, "\(said.end) \(said.notes)\(said.out)")
        check(
            "and leaves alone what robots.txt asks for",
            found.first { ($0["url"] as? String)?.hasSuffix("private/1") == true }?["end"] as? Int32
                == WebCommand.End.notAllowed.rawValue && said.end == WebCommand.End.notAllowed.rawValue, said.notes)
        check("one site gets its pauses", CACurrentMediaTime() - start > 3)
    }

    private func serve(_ script: URL) async {
        let program = Process(), out = Pipe()
        program.executableURL = script
        program.arguments = ["serve"]
        (program.standardOutput, program.standardError) = (out, FileHandle.nullDevice)
        guard (try? program.run()) != nil else { return check("serve starts", false) }
        let reader = out.fileHandleForReading
        let line = await Task.detached { String(decoding: reader.availableData, as: UTF8.self) }.value
        guard let url = URL(string: line.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "ws" else {
            program.terminate()
            return check("serve says its address", false, line)
        }

        // A web page that even knows the secret.
        await show("page/1")
        let script = """
            document.title = 'tries';
            const socket = new WebSocket('\(url.absoluteString)');
            socket.onopen = () => document.title = 'IN'; socket.onerror = () => document.title = 'out'; return '';
            """
        _ = try? await (page.engine as? any PageActions)?.run(script, [:])
        check("a web page does not get in, not even with the secret", await wait { self.page.title == "out" }, page.title)

        let task = URLSession(configuration: .ephemeral).webSocketTask(with: url)
        task.resume()
        func ask(_ id: Int, _ method: String, _ more: String = "{}") async -> String {
            try? await task.send(.string(#"{"id":\#(id),"method":"\#(method)","params":\#(more)}"#))
            while let answer = try? await task.receive() {
                if case .string(let words) = answer, words.contains("\"id\":\(id)") { return words }
            }
            return ""
        }
        check("a program does", await ask(1, "Browser.getVersion").contains("Chrome"))
        let new = await ask(2, "Target.createTarget", #"{"url":"\#(pages.appending(path: "page/2").absoluteString)"}"#)
        check("and gets pages", new.contains("targetId"), new)
        task.cancel(with: .normalClosure, reason: nil)
        program.interrupt()
        let isGone = await wait(8) { !program.isRunning }
        check("Control-C ends it with its browsers", isGone && program.terminationStatus == 130)
        if !isGone { program.terminate() }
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
