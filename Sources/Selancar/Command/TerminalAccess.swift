import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// The command `nua`: a link in a folder of the person, and the programs that may use it with their sign-ins.
@Observable
final class TerminalAccess {
    /// A program the person said yes to.
    struct Allowed: Codable, Equatable, Identifiable {
        var id = UUID()
        var path: String
        var name: String
        var maker: String?
        var team: String?
        var identifier: String?
        var runsOthers = false
        var profile: Profile.ID

        init(_ program: OutsideProgram, profile: Profile.ID) {
            (path, name, maker, team) = (program.path, program.name, program.maker, program.team)
            (identifier, runsOthers, self.profile) = (program.identifier, program.runsOthers, profile)
        }

        /// An update moves a program to another place, and its maker stays. One that nobody signed has only its place.
        func isSame(as other: OutsideProgram) -> Bool {
            if team != nil || other.team != nil {
                return team == other.team && identifier == other.identifier && identifier != nil
            }
            return path == other.path
        }
    }

    private(set) var allowed: [Allowed] = Preferences.load("commandPrograms", [])
    private(set) var isInstalled = false
    var problem: String?

    @ObservationIgnored weak var windows: WindowCenter?
    @ObservationIgnored private let window = OutsideWindow()
    @ObservationIgnored private var listener: Int32?
    @ObservationIgnored private var source: (any DispatchSourceRead)?
    /// One card at a time.
    @ObservationIgnored private var asking: Task<Profile.ID?, Never>?
    /// Who heard a no is not asked about again at once.
    @ObservationIgnored private var declined: [(program: OutsideProgram, at: ContinuousClock.Instant)] = []

    /// A check in the app starts the command itself and has nobody who could press a button. Nil in every other case.
    @ObservationIgnored var pretended: (caller: OutsideProgram?, answer: (OutsideProgram) -> Profile.ID?)?

    /// The person's own folder. A test has one of its own.
    @ObservationIgnored let home: URL
    let script: URL?

    init(home: URL? = nil, script: URL? = Bundle.main.resourceURL?.appending(path: "Command/nua")) {
        self.home = home ?? (AppFolders.isApart ? AppFolders.root.appending(path: "home") : .homeDirectory)
        self.script = script.flatMap { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) ? $0 : nil }
        look()
    }

    // MARK: The link

    var folder: URL { home.appending(path: ".local/bin", directoryHint: .isDirectory) }
    var link: URL { folder.appending(path: "nua") }
    /// The name of the command before 0.2.0. Who has it keeps it, for scripts that say so.
    var oldLink: URL { folder.appending(path: OldName.command) }
    /// For a terminal that does not look into this folder.
    static let pathLine = #"export PATH="$HOME/.local/bin:$PATH""#

    private func target(of link: URL) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: link.path(percentEncoded: false))
    }
    private var target: String? { target(of: link) }
    /// Made here once, by this Selancar or by one that lay elsewhere.
    private func isOurs(_ link: URL) -> Bool {
        target(of: link)?.hasSuffix(".app/Contents/Resources/Command/\(link.lastPathComponent)") == true
    }
    private var oldScript: URL? { script?.deletingLastPathComponent().appending(path: OldName.command) }

    func look() {
        // The person wanted the command when it still had its old name. A program of somebody else is never replaced.
        if let script, target == nil, let oldScript, target(of: oldLink) == oldScript.path(percentEncoded: false) {
            try? FileManager.default.createSymbolicLink(
                atPath: link.path(percentEncoded: false), withDestinationPath: script.path(percentEncoded: false))
        }
        isInstalled = script != nil && target == script?.path(percentEncoded: false)
        if isInstalled { open() } else { close() }
    }

    func install() {
        guard let script else { return }
        let files = FileManager.default, place = link.path(percentEncoded: false)
        problem = nil
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            if isOurs(link) { try files.removeItem(at: link) }
            guard target == nil, !files.fileExists(atPath: place) else {
                problem = say("Another program named nua is already in \(Self.short(folder)). Nothing was changed.")
                return look()
            }
            try files.createSymbolicLink(atPath: place, withDestinationPath: script.path(percentEncoded: false))
            // The old name of one that lay elsewhere leads here too.
            if isOurs(oldLink), let oldScript {
                try files.removeItem(at: oldLink)
                try files.createSymbolicLink(at: oldLink, withDestinationURL: oldScript)
            }
        } catch { problem = error.localizedDescription }
        look()
    }

    func remove() {
        problem = nil
        for link in [link, oldLink] where isOurs(link) {
            do { try FileManager.default.removeItem(at: link) } catch { problem = error.localizedDescription }
        }
        look()
    }

    static func short(_ folder: URL) -> String { (folder.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath }

    // MARK: Programs

    func forget(_ program: Allowed) { change { $0.removeAll { $0.id == program.id } } }

    private func change(_ body: (inout [Allowed]) -> Void) {
        body(&allowed)
        Preferences.save(allowed, "commandPrograms")
    }

    /// - Returns: The profile it may use, or nil after a no. Asks when it is new.
    private func profile(for program: OutsideProgram) async -> Profile.ID? {
        while true {
            if let known = allowed.first(where: { $0.isSame(as: program) }) {
                return windows?.profiles[known.profile] == nil ? nil : known.profile
            }
            declined.removeAll { ContinuousClock.now - $0.at > .seconds(120) }
            if declined.contains(where: { Allowed($0.program, profile: Profile.ID()).isSame(as: program) }) { return nil }
            guard let running = asking else { break }
            _ = await running.value
        }
        let task = Task { await ask(program) }
        asking = task
        let answer = await task.value
        asking = nil
        if let answer { change { $0.append(Allowed(program, profile: answer)) } } else { declined.append((program, .now)) }
        return answer
    }

    private func ask(_ program: OutsideProgram) async -> Profile.ID? {
        guard let windows else { return nil }
        if let pretended { return pretended.answer(program) }
        return await withCheckedContinuation { waiting in
            var answered = false
            let answer = { [window] (profile: Profile.ID?) in
                guard !answered else { return }
                answered = true
                window.hide()
                waiting.resume(returning: profile)
            }
            let card = TerminalCard(program: program, profiles: windows.profiles.all, answer: answer)
            window.show(card.ruledRing().themed(nil).environment(windows.motion)) { answer(nil) }
        }
    }

    // MARK: The door

    /// Only while the command is there, so nobody finds an open door who never wanted one.
    private func open() {
        guard listener == nil, windows != nil, let path = CommandWire.door(in: AppFolders.root) else { return }
        let folder = URL(filePath: path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        guard let socket = CommandWire.socket(at: path, { bind($0, $1, $2) }) else { return }
        chmod(path, 0o600)
        guard listen(socket, 8) == 0 else {
            Darwin.close(socket)
            return
        }
        listener = socket
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .main)
        source.setEventHandler { [weak self] in
            let next = accept(socket, nil, nil)
            guard next >= 0 else { return }
            MainActor.assumeIsolated { self?.serve(next) }
        }
        source.setCancelHandler { Darwin.close(socket) }
        source.resume()
        self.source = source
    }

    func close() {
        guard listener != nil else { return }
        source?.cancel()
        (source, listener) = (nil, nil)
        if let path = CommandWire.door(in: AppFolders.root) { unlink(path) }
    }

    /// After the windows are there.
    func begin(_ windows: WindowCenter) {
        self.windows = windows
        look()
    }

    private func serve(_ socket: Int32) {
        Task {
            let (words, caller) = await Self.hear(socket)
            let taken = await answer(words, pretended?.caller.map { .program($0) } ?? caller)
            await Self.send(taken, to: socket)
        }
    }

    @concurrent private static func hear(_ socket: Int32) async -> ([String], CommandCaller.Found) {
        _ = fcntl(socket, F_SETFL, 0)
        // Who connects and says nothing does not stay.
        var time = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let caller = CommandCaller.who(socket)
        let question = CommandWire.line(from: socket).flatMap { try? JSONDecoder().decode(CommandWire.Question.self, from: $0) }
        return (question?.words ?? [], caller)
    }

    @concurrent private static func send(_ taken: PageTaker.Taken, to socket: Int32) async {
        let head = CommandWire.Answer(end: taken.end.rawValue, notes: taken.notes, size: taken.data.count)
        if let line = try? JSONEncoder().encode(head), CommandWire.write(line + [10], to: socket) {
            CommandWire.write(taken.data, to: socket)
        }
        Darwin.close(socket)
    }

    private func answer(_ words: [String], _ caller: CommandCaller.Found) async -> PageTaker.Taken {
        func no(_ end: WebCommand.End, _ words: String) -> PageTaker.Taken { PageTaker.Taken(end: end, notes: [words]) }
        guard case .take(let command) = WebCommand.read(words), command.usesMyProfile else {
            return no(.misused, say("This was not understood."))
        }
        let program: OutsideProgram
        switch caller {
        case .program(let found): program = found
        case .ours: return no(.notAllowed, say("AI of Nua uses its own tools for this."))
        case .unknown: return no(.notAllowed, say("Nua could not find out which program this is."))
        }
        guard let id = await profile(for: program), let windows, let profile = windows.profiles[id] else {
            return no(.notAllowed, say("This was not allowed in Nua."))
        }
        let front = windows.windows.last { $0.shell.space.profile.id == id }?.shell
        let taker = PageTaker(command, on: windows.space(of: profile).engine, in: front?.stage?.backstage)
        defer { taker.close() }
        do throws(PageTaker.Failure) { return try await taker.take() } catch { return no(error.end, error.words) }
    }
}

/// A program wants to read pages as the person sees them.
struct TerminalCard: View {
    let program: OutsideProgram
    let profiles: [Profile]
    let answer: (Profile.ID?) -> Void
    @State private var profile: Profile.ID

    init(program: OutsideProgram, profiles: [Profile], answer: @escaping (Profile.ID?) -> Void) {
        (self.program, self.profiles, self.answer) = (program, profiles, answer)
        _profile = State(initialValue: profiles.first?.id ?? Profile.ID())
    }

    var body: some View {
        SheetForm(title: say("Let \(program.name) read websites as you?"), width: 440) {
            Section {
                LabeledContent {
                } label: {
                    Text(program.name)
                    Text(program.origin).words(12).foregroundStyle(program.isKnown ? Theme.quiet : Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help(program.path)
                if profiles.count > 1 {
                    SettingPicker(say("Profile"), selection: $profile) { ForEach(profiles) { Text($0.name).tag($0.id) } }
                }
            } footer: {
                Text(
                    say(
                        "With the command nua it can open any website with your sign-ins and read what you would see there, such as your mail. It gets no passwords or cookies and cannot press anything. This stays until you remove it in Settings."
                    )
                )
                .modifier(SettingsFooter()).fixedSize(horizontal: false, vertical: true)
            }
        } buttons: {
            Spacer()
            Button(say("Don’t Allow"), role: .cancel) { answer(nil) }.keyboardShortcut(.cancelAction)
            Button(say("Allow")) { answer(profile) }.buttonStyle(.main)
        }
    }
}

struct TerminalSettings: View {
    @Bindable var access: TerminalAccess
    let profiles: ProfileList

    var body: some View {
        if let script = access.script {
            Section {
                LabeledContent {
                    if access.isInstalled {
                        Button(say("Remove")) { access.remove() }.buttonStyle(.quiet)
                            .accessibilityLabel(say("Remove the command nua"))
                    } else {
                        Button(say("Install")) { access.install() }.buttonStyle(.quiet)
                            .accessibilityLabel(say("Install the command nua"))
                    }
                } label: {
                    Text(verbatim: "nua")
                    Text(
                        access.isInstalled
                            ? say("It is in \(TerminalAccess.short(access.folder)). Type nua --help in a terminal.")
                            : say(
                                "Puts a link into \(TerminalAccess.short(access.folder)). It leads to \(TerminalAccess.short(script))."
                            )
                    )
                    .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
                if let problem = access.problem {
                    Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                }
                if access.isInstalled {
                    LabeledContent {
                        Copying {
                            NSPasteboard.general.clearContents()
                            return NSPasteboard.general.setString(TerminalAccess.pathLine, forType: .string)
                        } drawn: { isCopied, press in
                            Button(action: press) { CopyWords(title: say("Copy"), isCopied: isCopied) }.buttonStyle(.quiet)
                        }
                        .accessibilityLabel(say("Copy the line for the terminal"))
                    } label: {
                        Text(say("Not found in the terminal?"))
                        Text(say("Add this line to the file .zshrc in your home folder: \(TerminalAccess.pathLine)"))
                            .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(access.allowed) { program in
                    LabeledContent {
                        Button(say("Remove")) { access.forget(program) }.buttonStyle(.quiet)
                            .accessibilityLabel(say("Remove \(program.name)"))
                    } label: {
                        Text(program.name)
                        Text(say("May read websites with the sign-ins of \(profiles[program.profile]?.name ?? "?")"))
                            .words(12).foregroundStyle(Theme.quiet)
                    }
                    .help(program.path)
                }
            } header: {
                Text(say("Nua in the Terminal"))
            } footer: {
                Text(
                    say(
                        "Takes websites as text, picture or PDF without opening a window. It starts with an empty profile each time. A program that wants your sign-ins has to ask you here first."
                    )
                )
                .modifier(SettingsFooter())
            }
            .settings(.terminal)
            .onAppear { access.look() }
        }
    }
}
