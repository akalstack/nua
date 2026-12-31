import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The steps before the first new tab. Every choice takes effect at once, so skipping keeps what is there:
/// the defaults on the first start (all AI, vertical tabs, automatic light or dark, nothing imported), and the person's own
/// choices when setup is shown again.
@Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case welcome, bring, passwords, ai, apps, search, look, pins, ready }
    /// Without the ones that this version, or a browser without AI, has nothing for.
    var steps: [Step] {
        possible.filter {
            switch $0 {
            case .apps: aiChoice != .none && shell.center != nil
            // Whoever brought some has them already.
            case .pins: shell.store.tabs.pinned.isEmpty && !shell.space.isPrivate
            default: true
            }
        }
    }
    private let possible: [Step]
    enum AIChoice: CaseIterable { case all, some, none }

    let shell: ShellModel
    private(set) var step = Step.welcome
    /// Where the next step comes from.
    private(set) var goesForward = true
    private(set) var aiChoice: AIChoice
    /// Importing, as in the card over a page.
    let bring: BringModel
    var importer: Importer { bring.importer }
    @ObservationIgnored var finish: () -> Void = {}
    /// After another language was chosen.
    func startAgain() { shell.windows?.startAgain() }
    /// The window in front again, after a sign-in in the browser.
    @ObservationIgnored var comesBack: () -> Void = {}

    var hasImported: Bool { bring.hasImported }

    init(shell: ShellModel) {
        self.shell = shell
        possible = Step.allCases.filter { $0 != .passwords || shell.space.passwords.isPossible }
        bring = BringModel(shell: shell)
        aiChoice = shell.ai.features == .all ? .all : shell.ai.features.isAllOff ? .none : .some
        if steps.contains(.passwords) { Task { await passwords.apple.check() } }
    }

    private func move(to next: Step) {
        goesForward = next.rawValue > step.rawValue
        if next == .apps { apps = AIList.order(AICore.apps, known: shell.center?.sources ?? []) }
        withAnimation(shell.motion.morph(.setupStep)) { step = next }
    }

    // MARK: Going on

    /// The main button of a step, and Return.
    func next() {
        if step == .bring, !hasImported, bring.start() { return }
        skip()
    }

    func skip() {
        if !canGoOn { return HandsOff.beep() }
        if isLeaving { return leave() }
        guard let next = neighbor(1) else { return leave() }
        move(to: next)
    }

    func back() {
        isLeaving = false
        if let previous = neighbor(-1) { move(to: previous) }
    }

    private func neighbor(_ offset: Int) -> Step? {
        guard let place = steps.firstIndex(of: step), steps.indices.contains(place + offset) else { return nil }
        return steps[place + offset]
    }

    // MARK: Search

    /// The same order for as long as the person has Selancar.
    let engines = SearchSettings.order
    var engine: SearchEngine? { shell.space.search.choice.engine }
    /// The search engine is the one thing that needs an answer.
    var canGoOn: Bool { step != .search || engine != nil }
    /// The person wants to end setup, and only the search engine was missing.
    private var isLeaving = false

    func choose(_ engine: SearchEngine) {
        withAnimation(shell.motion.morph(.setupStep)) { shell.space.search.chooseInSetup(engine) }
    }

    /// Ends setup from any step.
    func leave() {
        guard engine == nil else { return end() }
        guard step != .search else { return HandsOff.beep() }
        isLeaving = true
        move(to: .search)
    }

    private func end() {
        openPins()
        bring.isInView = false
        finish()
    }

    // MARK: Pins

    /// In the order they were chosen.
    private(set) var pins: [KnownSite] = []

    func toggle(_ site: KnownSite) {
        withAnimation(shell.motion.morph(.setupStep)) {
            if pins.contains(site) { pins.removeAll { $0 == site } } else { pins.append(site) }
        }
    }

    /// They sleep until somebody opens them.
    private func openPins() {
        guard !pins.isEmpty, shell.store.tabs.pinned.isEmpty else { return }
        var data = ImportedData()
        data.tabs = pins.map { ImportedData.Tab(url: $0.url, title: $0.name, isPinned: true) }
        _ = shell.store.add(data)
        pins = []
    }

    /// The tiles in the picture of the window.
    var tiles: [String] { step == .pins || !pins.isEmpty ? pins.map(\.name) : bring.arrived }

    // MARK: The default browser

    enum DefaultChoice: CaseIterable { case make, week, notNow }
    /// None in advance.
    private(set) var defaultChoice: DefaultChoice?
    /// It is not asked when Selancar is the default already.
    @ObservationIgnored private(set) lazy var asksForDefault = shell.defaultBrowser.canAsk && !shell.defaultBrowser.isMine

    /// macOS asks right away. When the answer there is no, nothing is chosen.
    func choose(_ choice: DefaultChoice) {
        defaultChoice = choice
        guard choice != .notNow, !shell.defaultBrowser.isMine else { return }
        Task {
            if choice == .make { await shell.defaultBrowser.ask() } else { await shell.defaultBrowser.tryForAWeek() }
            if !shell.defaultBrowser.isMine, defaultChoice == choice { defaultChoice = nil }
        }
    }

    // MARK: Your AIs

    /// In the order of the moment this step came into view. Nothing moves after that.
    private(set) var apps = AICore.apps

    // MARK: Choices

    func choose(_ choice: AIChoice) {
        withAnimation(shell.motion.morph(.setupStep)) {
            aiChoice = choice
            switch choice {
            case .all: shell.ai.set(.all)
            // Begins with everything on, so there is something to turn off.
            case .some: if shell.ai.features.isAllOff { shell.ai.set(.all) }
            case .none: shell.ai.set(AIFeatures.none)
            }
        }
    }

    func choose(_ tabs: TabLayout) { withAnimation(shell.motion.morph(.tabLayout)) { shell.look.set(tabs) } }

    // MARK: Passwords

    var passwords: Passwords { shell.space.passwords }
    func choose(_ place: PasswordPlace) {
        guard passwords.canChoose(place) else { return }
        withAnimation(shell.motion.morph(.setupStep)) {
            passwords.choose(place)
        }
    }

    // MARK: Keyboard

    func handle(_ event: NSEvent) -> Bool {
        // The arrows move in the primary password while the person types it.
        if NSApp.keyWindow?.firstResponder is NSTextView, 123...126 ~= event.keyCode { return false }
        switch event.keyCode {
        case 36, 76: next()
        case 53: leave()
        case 123: back()
        case 124: skip()
        case 125: change(by: 1)
        case 126: change(by: -1)
        default: return false
        }
        return true
    }

    private func change(by offset: Int) {
        func neighbor<Value: Equatable>(_ values: [Value], _ current: Value) -> Value {
            values[min(max((values.firstIndex(of: current) ?? 0) + offset, 0), values.count - 1)]
        }
        switch step {
        case .bring: if let browser = bring.browser { bring.choose(neighbor(bring.browsers, browser)) }
        case .ai: choose(neighbor(AIChoice.allCases, aiChoice))
        case .passwords: choose(neighbor(PasswordPlace.allCases.filter(passwords.canChoose), passwords.place))
        case .search:
            guard let engine else { return choose(offset > 0 ? engines[0] : engines[engines.count - 1]) }
            choose(neighbor(engines, engine))
        case .look: choose(neighbor(TabLayout.allCases, shell.look.tabs))
        case .welcome, .apps, .pins, .ready: break
        }
    }
}
