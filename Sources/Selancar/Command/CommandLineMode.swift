import AppKit
import SelancarChromium
import SelancarCore

/// Selancar as a command in a terminal: no window, nothing in the Dock, and an empty folder that is gone afterwards. It runs
/// beside a Selancar that is open and knows nothing of it.
enum CommandLineMode {
    /// What the engine and macOS say goes nowhere. Only our words reach the terminal.
    private struct Terminal {
        let out = dup(STDOUT_FILENO), errors = dup(STDERR_FILENO)
        let isSeen = isatty(STDOUT_FILENO) == 1

        init() {
            let nowhere = open("/dev/null", O_WRONLY)
            dup2(nowhere, STDOUT_FILENO)
            dup2(nowhere, STDERR_FILENO)
            close(nowhere)
        }

        func tell(_ words: String) {
            try? FileHandle(fileDescriptor: errors).write(contentsOf: Data("selancar: \(words)\n".utf8))
        }
        func write(_ data: Data) throws { try FileHandle(fileDescriptor: out).write(contentsOf: data) }
    }

    static func run() -> Never {
        let given = Array(CommandLine.arguments.dropFirst(2)), terminal = Terminal()
        signal(SIGPIPE, SIG_IGN)
        switch WebCommand.read(given) {
        case .help:
            try? terminal.write(Data(help.utf8))
            leave(.done)
        case .version:
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            try? terminal.write(Data((version + "\n").utf8))
            leave(.done)
        case .wrong(let why):
            terminal.tell(why)
            terminal.tell(say("selancar --help shows how it is used."))
            leave(.misused)
        case .take(let command):
            if command.output == nil, terminal.isSeen, command.kind == .screenshot || command.kind == .pdf {
                terminal.tell(say("Say where it should go, such as -o page.\(command.kind == .pdf ? "pdf" : "png")."))
                leave(.misused)
            }
            if command.usesMyProfile { askOpenSelancar(command, given, terminal) }
            take(command, terminal)
        }
    }

    private static func leave(_ end: WebCommand.End) -> Never { leave(end.rawValue) }
    private static func leave(_ code: Int32) -> Never {
        AppFolders.removeScratch()
        exit(code)
    }

    private static func take(_ command: WebCommand, _ terminal: Terminal) -> Never {
        guard ChromiumEngine.isBundled else {
            terminal.tell(say("This Selancar has no engine for this."))
            leave(.failed)
        }
        AppFolders.removeOldCommands()
        Front.startUnseen()
        takeLists(to: AppFolders.root.appending(path: "Chromium", directoryHint: .isDirectory))
        var code = WebCommand.End.failed.rawValue, interrupts: [any DispatchSourceSignal] = []
        let folder = AppFolders.root.appending(path: "Chromium", directoryHint: .isDirectory)
        _ = ChromiumEngine.run(
            folder: folder, profile: "Default", isTest: true, arguments: ["Selancar", "--disable-component-update"],
            isWhole: { false }
        ) { engine in
            NSApp.setActivationPolicy(.prohibited)
            for number in [SIGINT, SIGTERM, SIGHUP] {
                signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
                source.setEventHandler {
                    AppFolders.removeScratch()
                    _exit(128 + number)
                }
                source.resume()
                interrupts.append(source)
            }
            Task {
                code = await finish(command, terminal, PageTaker(command, on: engine)).rawValue
                engine.quit()
            }
        }
        withExtendedLifetime(interrupts) {}
        leave(code)
    }

    /// Google's lists of dangerous sites need minutes to arrive, which no command has. Those that Selancar has already are used.
    /// They are the same for everybody and say nothing about the person.
    private static func takeLists(to folder: URL) {
        let name = "Safe Browsing", files = FileManager.default
        let known = AppFolders.ofOpenSelancar.appending(path: "Chromium").appending(path: name, directoryHint: .isDirectory)
        // A test never looks into the folder of the person, not even for these.
        guard !LaunchOptions.takesAll || ProcessInfo.processInfo.environment["SELANCAR_OPEN_DATA"] != nil else { return }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? files.copyItem(at: known, to: folder.appending(path: name))
    }

    /// With the sign-ins of the person. Only the Selancar that is open has them, and it asks the person.
    private static func askOpenSelancar(_ command: WebCommand, _ given: [String], _ terminal: Terminal) -> Never {
        guard let door = CommandWire.door(in: AppFolders.ofOpenSelancar), let (answer, data) = CommandWire.ask(given, at: door)
        else {
            terminal.tell(
                say("Your sign-ins are only there while Selancar is open, with this command installed in its Settings."))
            leave(.notAllowed)
        }
        answer.notes.forEach(terminal.tell)
        let end = WebCommand.End(rawValue: answer.end) ?? .failed
        guard end == .done || end == .refused else { leave(end) }
        leave(give(data, command, terminal) ? end : .failed)
    }

    private static func give(_ data: Data, _ command: WebCommand, _ terminal: Terminal) -> Bool {
        do {
            if let file = command.output {
                try data.write(to: URL(filePath: file), options: .atomic)
            } else {
                try terminal.write(data)
            }
            return true
        } catch {
            // The next program has read enough, as with `head`.
            if (error as NSError).underlyingErrors.contains(where: { ($0 as NSError).code == Int(EPIPE) }) { return true }
            terminal.tell(error.localizedDescription)
            return false
        }
    }

    private static func finish(_ command: WebCommand, _ terminal: Terminal, _ taker: PageTaker) async -> WebCommand.End {
        defer { taker.close() }
        do throws(PageTaker.Failure) {
            let taken = try await taker.take()
            taken.notes.forEach(terminal.tell)
            guard give(taken.data, command, terminal) else { return .failed }
            return taken.end
        } catch {
            terminal.tell(error.words)
            return error.end
        }
    }

    private static var help: String {
        say(
            """
            selancar takes a page from the web without opening a window.

              selancar markdown <address>     the main text as Markdown, with tables and links
              selancar text <address>         the main text as plain text
              selancar html <address>         the page after its scripts ran
              selancar links <address>        every link, one in a line
              selancar screenshot <address>   a picture (PNG)
              selancar pdf <address>          the page on paper
              selancar extract <address> --spec '{"title": "h1"}'
                                              values by CSS selectors, see below

            Options:
              -o, --output <file>     write into a file instead of the terminal
              --json                  as JSON, for markdown, text, html, links
              --csv                   as CSV, for extract
              --whole                 everything, also menus and footers, for markdown and text
              --wait-for <selector>   wait until this is in sight
              --timeout <seconds>     at most, 30 if you say nothing
              --full-page             the whole length of the page, for screenshot
              --size <W>x<H>          of the page, 1280x800 if you say nothing
              --local                 allow addresses of this Mac and your home network
              --my-profile            with your own sign-ins. Selancar has to be open and asks you first

            extract takes one value for each name, or a list with "rows":
              --spec '{"rows": ".product", "name": "h3", "price": ".price", "link": "a@href"}'

            Each time it starts with an empty profile and deletes it afterwards.

            It ends with 0 when all went well, 1 for a failure, 2 for a mistake in the command, 3 when the page did not load, 4 when the site answered with an error, 5 when it took too long, 6 when the site needs a person, 7 when Selancar warns of the site, and 8 when it was not allowed.
            """) + "\n"
    }
}
