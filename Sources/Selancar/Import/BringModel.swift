import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Importing from another browser: from whom, what, and into which profile. The step in setup and the card over a page are
/// two looks at this. An import that runs belongs to the app, so it goes on when nobody looks.
@Observable
final class BringModel {
    let shell: ShellModel
    let browsers: [InstalledBrowser]
    private(set) var browser: InstalledBrowser?
    /// The people who use that browser. Only shown when there are several.
    private(set) var profiles: [OtherBrowser.Profile] = []
    var profile: OtherBrowser.Profile? { didSet { if profile != oldValue { follow() } } }
    var brings = Set(ImportKind.allCases)
    let importer: Importer
    /// Over a page, and not in setup.
    let isCard: Bool
    /// What of it can be seen. Otherwise a note says how it went.
    @ObservationIgnored var isInView = true

    var hasImported: Bool { if case .done = importer.state { true } else { false } }
    var isWorking: Bool { importer.state == .working }

    /// - Parameter again: Begins with what went into this profile the last time.
    init(shell: ShellModel, isCard: Bool = false, again: Bool = false, browsers: [InstalledBrowser] = InstalledBrowser.all()) {
        self.shell = shell
        self.isCard = isCard
        self.browsers = browsers
        // Nothing goes into a private window.
        current = shell.windows.map { $0.profiles[shell.space.profile.id] ?? $0.profiles.first }?.id ?? shell.space.profile.id
        goal = .profile(current)
        importer = Importer(space: shell.space, store: shell.store)
        importer.didBring = { [weak self] in self?.celebrate() }
        aimForView()
        let last = again ? shell.windows?.importPairs.source(into: current) : nil
        wanted = last?.profile
        choose(browsers.first { $0.id == last?.browser } ?? browsers.first)
    }

    // MARK: From

    /// The profile to begin with, once the names are read.
    @ObservationIgnored private var wanted: String?

    func choose(_ next: InstalledBrowser?) {
        guard next != browser, !isWorking else { return }
        browser = next
        profiles = []
        profile = nil
        (needsFile, isRefused, refusal) = (false, false, nil)
        primary = ""
        importer.reset()
        look()
    }

    /// Its data cannot be read, so the browser saves a file and the person chooses it.
    private(set) var needsFile = false
    /// macOS keeps the folder of the browser closed. Whoever clicks Import is asked to open it.
    private(set) var isRefused = false
    /// The person did not open it, or chose another one.
    private(set) var refusal: String?

    func look() {
        guard let next = browser, !isWorking else { return }
        Task { await look(at: next) }
    }

    private func look(at next: InstalledBrowser) async {
        let access = await Importer.access(to: next.source)
        let found = access == .open ? await Importer.profiles(of: next.source) : []
        guard browser == next else { return }
        withAnimation(shell.motion.morph(.setupStep)) {
            profiles = found
            isRefused = access == .refused
            needsFile = found.isEmpty && !isRefused
        }
        if !found.contains(where: { $0 == profile }) { profile = found.first { $0.id == wanted } ?? found.first }
    }

    // MARK: To

    /// The profile in view.
    @ObservationIgnored private let current: Profile.ID
    private(set) var goal: ImportGoal
    /// From here on it does not follow the other side any more.
    private(set) var isGoalChosen = false
    /// The profile it goes into, when there is one already.
    private(set) var goalSpace: Space?

    /// A choice that nobody has is not shown in setup.
    var showsGoal: Bool { shell.windows.map { isCard || $0.hasSeveralProfiles } ?? false }
    var goals: [Profile] { shell.windows?.profiles.all ?? [] }
    var newGoal: ImportGoal? { profile.flatMap { ImportGoal.new(for: $0.name, in: goals) } }
    var goalProfile: Profile? { if case .profile(let id) = goal { goals.first { $0.id == id } } else { nil } }
    var goalName: String {
        switch goal {
        case .profile: goalProfile?.displayName ?? shell.space.profile.displayName
        case .new(let name): name
        }
    }

    func choose(_ next: ImportGoal) {
        guard !isWorking else { return }
        isGoalChosen = true
        goal = next
        aimForView()
    }

    /// The other side changed.
    private func follow() {
        guard showsGoal, !isWorking else { return }
        if isGoalChosen {
            // A new one is named like the one on the other side.
            if case .new = goal, let newGoal { goal = newGoal }
            return
        }
        guard let center = shell.windows, let browser, let profile else { return }
        goal = .suggested(
            for: profile.name, in: goals, current: current,
            before: center.importPairs.goal(of: .init(browser: browser.id, profile: profile.id)))
        aimForView()
    }

    private func aimForView() {
        if let center = shell.windows, let goalProfile {
            goalSpace = center.space(of: goalProfile)
        } else {
            goalSpace = shell.windows == nil ? shell.space : nil
        }
    }

    /// Only a word to it. Different names can be meant.
    var note: String? {
        guard showsGoal, !hasImported, let browser, let profile, !needsFile, profiles.count > 1,
            !ImportGoal.isSameName(profile.name, goalName)
        else { return nil }
        return say("“\(profile.name)” of \(browser.name) goes into “\(goalName)” of Selancar.")
    }

    /// The import begins now, so a new profile is made now.
    private func aim() {
        guard let center = shell.windows else { return }
        if case .new(let name) = goal { goal = .profile(center.addProfile(name).id) }
        let profile = goalProfile ?? center.profiles.first
        goal = .profile(profile.id)
        aimForView()
        importer.aim(at: center.space(of: profile)) { [weak center, shell] in
            center?.store(for: profile.id, beside: shell) ?? shell.store
        }
        center.bringing = self
        if let browser, let from = self.profile {
            center.importPairs.remember(.init(browser: browser.id, profile: from.id), into: profile.id)
        }
    }

    /// Nobody looked when it ended.
    private func tell() {
        guard let center = shell.windows, !isInView, center.bringing === self else {
            if isInView, shell.windows?.bringing === self { shell.windows?.bringing = nil }
            return
        }
        center.front?.notify(
            Notice(
                text: hasImported ? say("The import to \(goalName) is done") : say("The import to \(goalName) did not work"),
                length: .important, action: (say("Show"), { [weak center] in center?.front?.openImport(false) })))
    }

    // MARK: Bringing

    var passwords: Passwords { goalSpace?.passwords ?? shell.space.passwords }
    /// What can be brought from the chosen browser.
    var kinds: [ImportKind] {
        let givesSecrets =
            passwords.isPossible && goalSpace?.isPrivate != true && browser?.source.bringsSecrets == true
        return ImportKind.allCases.filter { !$0.isSecret || givesSecrets }
    }
    /// Another place keeps the passwords. Then only they are left out. A new profile keeps its own at first.
    func canBring(_ kind: ImportKind) -> Bool { kind != .passwords || goalSpace.map { $0.passwords.place == .selancar } ?? true }
    func isBringing(_ kind: ImportKind) -> Bool { kinds.contains(kind) && brings.contains(kind) && canBring(kind) }
    /// The primary password of Firefox or Zen, for as long as the person types it.
    var primary = ""

    /// Reads them right here, or lets the person choose the file their browser saved.
    /// - Returns: False when nothing was chosen to bring.
    @discardableResult func start() -> Bool {
        guard !isWorking else { return true }
        guard let browser, !needsFile else {
            chooseFile()
            return true
        }
        let wanted = Set(kinds.filter(isBringing))
        guard !wanted.isEmpty else { return false }
        Task {
            if isRefused {
                guard await openDoor(browser) else { return }
                await look(at: browser)
                // Several people use it, and only now their names can be read.
                guard !needsFile, profiles.count < 2 else { return }
            }
            guard let profile, !isWorking else { return }
            aim()
            await importer.run(browser.source, profile, wanted)
            tell()
        }
        return true
    }

    /// Only the kind that did not work.
    func tryAgain(_ kind: ImportKind) {
        guard !isWorking, let browser, let profile else { return }
        let typed = Secret(primary)
        primary = ""
        Task {
            guard await openDoor(browser, for: kind) else { return }
            aim()
            await importer.run(browser.source, profile, [kind], primary: typed, again: true)
            tell()
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = say("Choose the file your other browser saved.")
        panel.prompt = say("Import")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        bring(file)
    }

    func bring(_ file: URL) {
        guard !isWorking else { return }
        let givesPasswords = brings.contains(.passwords) && passwords.isPossible && canBring(.passwords)
        Task {
            aim()
            await importer.run(file, bringsPasswords: givesPasswords)
            tell()
        }
    }

    /// The names slide into the picture.
    private(set) var arrived: [String] = []
    private func celebrate() { withAnimation(shell.motion.morph(.setupStep)) { arrived = importer.names } }

    // MARK: After it

    var canGoOn: Bool { profiles.count > 1 || browsers.count > 1 }

    /// The next one of the same browser, and its own goal.
    func another() {
        guard !isWorking else { return }
        let next = profiles.firstIndex { $0 == profile }.map { ($0 + 1) % profiles.count }
        shell.windows?.bringing = nil
        isGoalChosen = false
        importer.reset()
        if let next, profiles.count > 1 { profile = profiles[next] }
    }

    /// Not when it is in view already.
    var canOpenGoal: Bool { goalProfile.map { $0.id != shell.windows?.front?.space.profile.id } ?? false }
    func openGoal() { if let goalProfile { shell.windows?.show(goalProfile.id) } }

    // MARK: Asking macOS

    /// Shows the Mac's own window for files, right at the folder. macOS takes the person's choice there as a yes for this
    /// folder. Tests answer it themselves.
    @ObservationIgnored var askAccess: @MainActor (_ folder: URL, _ message: String) -> URL? = BringModel.askForFolder

    static func askForFolder(_ folder: URL, _ message: String) -> URL? {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.allowsMultipleSelection) = (false, true, false)
        panel.directoryURL = folder
        panel.message = message
        panel.prompt = say("Allow Access")
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// - Returns: Whether the folder is open now.
    private func openDoor(_ browser: InstalledBrowser, for kind: ImportKind? = nil) async -> Bool {
        guard await Importer.access(to: browser.source, for: kind) == .refused else { return true }
        let door = browser.source.door(in: AppFolders.otherBrowsers, for: kind)
        refusal = nil
        guard
            let chosen = askAccess(
                door,
                say("macOS keeps this folder closed. Allow access, so Selancar can read what you chose from \(browser.name)."))
        else {
            refusal = say("Without access nothing was read. You can choose a file from \(browser.name) instead.")
            return false
        }
        guard OtherBrowser.isSame(chosen, door) else {
            refusal = say("That is another folder. Leave the one that is shown, and choose Allow Access.")
            return false
        }
        guard await Importer.access(to: browser.source, for: kind) != .refused else {
            refusal = say("macOS still keeps the folder closed. You can choose a file from \(browser.name) instead.")
            return false
        }
        return true
    }
}
