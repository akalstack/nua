import AppKit
import NuaAI
import NuaCore
import NuaEngine
import SwiftUI
import Testing

@testable import Nua

/// Everything that opens over a window or beside it, by the name of its view. A new one gets a line here and in `make`,
/// and `every dialog is tested` fails until it has.
enum Dialog: String, CaseIterable, CustomTestStringConvertible {
    // Cards that hang on the window.
    case ImportCard, SearchEngineCard, ProblemsSheet
    // Sheets of SwiftUI.
    case AddressEditor, CardEditor, ProxyEditor, ConnectOutside, OutsideDetails, LoginEditor, MovingSheet, MacroForm
    case SkillEditor, SkillReview, GalleryUpdateAll, SkillAddress, AddConnector, VersionSheet, SearchEngineForm, BookmarkForm
    case QuickLinkForm, MemoryPage, ModelsSheet, AddModel, TidyReview, RoutineEditor, FilmSaveSheet
    // Small windows with an arrow.
    case SettingsAbout, TabPreview, DraftPreview, ExtensionList, ActivityList
    // Windows of their own.
    case OutsideCard, TerminalCard

    enum Kind { case card, sheet, popover, panel }

    var kind: Kind {
        switch self {
        case .ImportCard, .SearchEngineCard, .ProblemsSheet: .card
        case .SettingsAbout, .TabPreview, .DraftPreview, .ExtensionList, .ActivityList: .popover
        case .OutsideCard, .TerminalCard: .panel
        default: .sheet
        }
    }

    var testDescription: String { rawValue }
}

private final class DialogBrowser: BrowserEngine {
    let kept = PretendPasswords(), pretend = PretendExtensions()
    var passwords: (any PasswordEngine)? { kept }
    var extensions: (any ExtensionEngine)? { pretend }
    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

private final class PretendForms: FormEngine {
    func savedForms() async throws(PageControlError) -> SavedForms { SavedForms() }
    func save(_ address: SavedAddress) async throws(PageControlError) {}
    func save(_ card: SavedCard, number: Secret?) async throws(PageControlError) {}
    func deleteForm(_ id: String) {}
}

/// What the dialog wants and what it has, seen from inside. It changes nothing.
nonisolated private final class Witness: @unchecked Sendable {
    var wants: CGFloat = 0
    var has: CGFloat = 0

    struct Look: Layout {
        let witness: Witness
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            guard let view = subviews.first else { return }
            witness.has = bounds.height
            witness.wants = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            view.place(at: bounds.origin, proposal: proposal)
        }
    }

    @MainActor func looking(at view: some View) -> AnyView { AnyView(Look(witness: self) { view }) }
}

/// Opens a view with what SwiftUI has for it, as the app does.
private struct Opener: View {
    let kind: Dialog.Kind
    let view: AnyView
    @State private var isOpen = false

    var body: some View {
        let isShown = Binding(get: { isOpen }, set: { isOpen = $0 })
        let place = Color.clear.frame(width: 40, height: 40).onAppear { isOpen = true }
        if kind == .popover {
            place.popover(isPresented: isShown, arrowEdge: .bottom) { view }
        } else {
            place.sheet(isPresented: isShown) { view }
        }
    }
}

extension AppTests {
    /// Every dialog in the window, sheet or popover it has in the app. macOS sizes each of them in another way, so one that
    /// looks right at the size it asks for can still be cut when it opens.
    @Suite struct DialogTests {
        private let engine = DialogBrowser()
        private let ai = PretendAI()
        private let shell: ShellModel
        private let window: BrowserWindow
        private let outside = OutsideWindow()
        private let steps = Steps()

        @Observable final class Steps { var all: [CoreStep] = [] }

        init() {
            (shell, window) = testWindow(engine: engine, ai: .temporary(api: ai.api))
            shell.ai.set(.all)
            shell.space.search.choose(.duckDuckGo)
            shell.extensions.attach(to: window)
            shell.store.attach(to: window)
            AccessibilityTree.listen()
        }

        // MARK: What is in them

        private static let word = "Penanggungjawab"
        /// Longer than any place for it.
        private static let sentence =
            "A name that somebody gave without a thought about how much room there is for it anywhere in a small window"

        private func skill(_ isLong: Bool) -> SkillText {
            SkillText(
                title: isLong ? Self.sentence : "Tide notes", description: isLong ? Self.sentence : "Writes down tides.",
                text: Array(repeating: "Write the high tide first.", count: isLong ? 80 : 1).joined(separator: "\n"),
                sites: isLong ? (1...9).map { "tides\($0).example" } : [], starts: [], opensAll: false, atOnce: false,
                connectors: [], roles: [], needs: [], maker: "Harbor club", license: "MIT", files: [])
        }

        private func skill(_ id: String, _ isLong: Bool) -> Skill {
            Skill(
                id: id, name: id, skill: skill(isLong), source: .own, aiPicks: true, offIn: [], addedAt: 0, changedAt: 0,
                leftOut: [], earlier: 1)
        }

        private func step(_ number: Int) -> CoreStep {
            CoreStep(
                id: "\(number)", kind: .read, title: "Read page \(number)", words: nil, here: nil, site: "a.example",
                url: "https://a.example", pageTitle: "Waves", state: .done, before: nil, after: nil, important: false,
                canUndo: true, startedAt: 0, endedAt: 1)
        }

        private func program(_ isLong: Bool) -> OutsideProgram {
            OutsideProgram(
                path: isLong
                    ? "/Applications/" + Array(repeating: "A long folder", count: 9).joined(separator: "/") : "/bin/helper",
                name: isLong ? Self.sentence : "helper", maker: isLong ? nil : "Harbor club", team: isLong ? nil : "TEAM",
                identifier: isLong ? nil : "a.helper", runsOthers: false)
        }

        private func profiles(_ isLong: Bool) -> [Profile] {
            (0..<(isLong ? 9 : 1)).map { Profile(name: isLong ? "\(Self.sentence) \($0)" : "Personal", color: .blue) }
        }

        /// Two hundred made-up ones, or one.
        private func passwords(_ isLong: Bool) async -> Passwords {
            for number in 0..<(isLong ? 1_200 : 1) {
                engine.kept.saved["\(number)"] = NewLogin(
                    url: "https://site\(number).example", username: isLong ? Self.sentence : "ann", password: Secret("made-up"))
            }
            let passwords = Passwords(engine: engine.kept, file: nil)
            passwords.identify = { true }
            await passwords.unlock()
            await passwords.refresh()
            return passwords
        }

        // One line for each, so it can be as long as there are dialogs.
        private func make(_ dialog: Dialog, _ isLong: Bool) async throws -> AnyView {
            let center = try #require(shell.center), skills = try #require(shell.skills), long = Self.sentence
            switch dialog {
            case .ImportCard:
                let browsers = (0..<(isLong ? 9 : 1)).map {
                    InstalledBrowser(source: .chrome, name: isLong ? "\(long) \($0)" : "Chrome", icon: NSImage())
                }
                return AnyView(Nua.ImportCard(model: BringModel(shell: shell, isCard: true, browsers: browsers)) {})
            case .SearchEngineCard: return AnyView(Nua.SearchEngineCard(shell: shell) {})
            case .ProblemsSheet:
                let problem = PageProblem(.couldNotLoad(try #require(URL(string: "https://a.example")), reason: long))
                return AnyView(
                    Nua.ProblemsSheet(
                        site: "a.example", problems: isLong ? Array(repeating: problem, count: 30) : [problem], reload: {},
                        clear: {}, close: {}))
            case .AddressEditor:
                var address = SavedAddress()
                if isLong { (address.id, address.name, address.street) = ("a", long, "\(long)\n\(long)") }
                return AnyView(Nua.AddressEditor(engine: PretendForms(), address: address) {})
            case .CardEditor:
                var card = SavedCard()
                if isLong { (card.id, card.title, card.holder) = ("a", long, long) }
                return AnyView(Nua.CardEditor(engine: PretendForms(), card: card) {})
            case .ProxyEditor:
                let proxy = ProfileProxy(file: nil, id: "proxy.test", keys: KeysInMemory())
                return AnyView(Nua.ProxyEditor(profile: profiles(isLong)[0], proxy: proxy) {})
            case .ConnectOutside:
                return AnyView(
                    Nua.ConnectOutside(apps: try #require(center.shared.otherApps), known: isLong ? KnownApp.of("codex") : nil) {}
                )
            case .OutsideDetails:
                let apps = try #require(center.shared.otherApps)
                apps.all = [
                    OutsideApp(
                        id: "a", name: isLong ? long : "Helper", known: nil, profile: shell.profile.id, mode: .askBeforeActing,
                        paused: false, mayOpen: false, program: program(isLong), stranger: isLong ? program(true) : nil,
                        addedAt: 0, usedAt: nil)
                ]
                return AnyView(Nua.OutsideDetails(shell: shell, apps: apps, id: "a") {})
            case .LoginEditor:
                let passwords = await passwords(false)
                return AnyView(
                    Nua.LoginEditor(
                        passwords: passwords,
                        login: isLong ? SavedLogin(id: "0", site: "https://a.example/\(Self.word)", username: long) : nil
                    ).asSheet())
            case .MovingSheet:
                let moving = PasswordMoving(await passwords(isLong))
                guard isLong else { return AnyView(Nua.MovingSheet(moving: moving)) }
                // What it says at the end.
                let file = FileManager.default.temporaryDirectory.appending(path: "moving-\(UUID().uuidString).csv")
                moving.goal = .table
                moving.identify = { _ in true }
                moving.chooseFile = { _, _ in file }
                await moving.move()
                guard case .done(let done) = moving.state else { throw Missing(what: "the file: \(moving.problem ?? "")") }
                #expect(done.logins == 1_200)
                return AnyView(Nua.MovingSheet(moving: moving))
            case .MacroForm:
                let target = MacroTarget(role: "button", names: [isLong ? long : "Skip"])
                let macro = Macro(
                    name: isLong ? long : "Skip", sites: ["a.example"],
                    steps: (0..<(isLong ? 30 : 1)).map { _ in MacroStep(.click(target)) })
                return AnyView(Nua.MacroForm(shell: shell, draft: Macros.Draft(macro: macro, isNew: !isLong)))
            case .SkillEditor:
                return AnyView(
                    Nua.SkillEditor(shell: shell, skills: skills, draft: Skills.Draft(skill: nil, text: skill(isLong))) {})
            case .SkillReview:
                skills.review = Skills.Review(
                    draft: SkillDraft(
                        skill: skill(isLong), source: .file(name: "tides.md"), leftOut: isLong ? ["run.sh", "tides.py"] : [],
                        warnings: isLong ? [long, long] : []), old: isLong ? skill("old", false) : nil)
                return AnyView(Nua.SkillReview(shell: shell, skills: skills) {})
            case .GalleryUpdateAll:
                let updates = (0..<(isLong ? 12 : 1)).map { number in
                    GalleryUpdate(
                        id: "\(number)", title: isLong ? long : "Tide notes",
                        what: .skill(
                            SkillUpdate(
                                skill: "s", item: "\(number)", version: 2, isEdited: isLong, newSites: [], newServices: [],
                                leavesSites: false), old: skill("s", false), new: skill(isLong)), asks: isLong ? [long] : [],
                        isEdited: isLong)
                }
                return AnyView(Nua.GalleryUpdateAll(shell: shell, all: UpdateAll(updates)) {})
            case .SkillAddress:
                skills.problem = isLong ? "\(long). \(long)." : nil
                return AnyView(Nua.SkillAddress(skills: skills) {})
            case .AddConnector: return AnyView(Nua.AddConnector(connectors: center.connectors) { _ in })
            case .VersionSheet:
                return AnyView(
                    Nua.VersionSheet(
                        now: skill(false).words, version: SkillVersion(number: 1, until: 0, skill: skill(isLong)), close: {},
                        bringBack: {}))
            case .SearchEngineForm:
                let own = try SearchEngine(name: "Tides", address: "https://tides.example/\(Self.word)/find?q=%s")
                return AnyView(
                    Nua.SearchEngineForm(engine: isLong ? own : nil, search: shell.space.search).environment(\.isOnField, false))
            case .BookmarkForm:
                let url = try #require(URL(string: "https://a.example/\(isLong ? Self.word : "")"))
                return AnyView(Nua.BookmarkForm(shell: shell, bookmark: Bookmark(isLong ? long : "Tides", url: url)))
            case .QuickLinkForm:
                let address = isLong ? "https://tides.example/harbors/ORD-12345/orders?day=2026-01-01&place=north" : ""
                return AnyView(Nua.QuickLinkForm(shell: shell, draft: QuickLinks.Draft(link: nil, address: address)))
            case .MemoryPage:
                _ = try await center.open()
                for number in 0..<(isLong ? 25 : 1) { _ = await center.memory.add(isLong ? "\(long) \(number)" : "Lives here") }
                return AnyView(Nua.MemoryPage(shell: shell, memory: center.memory) {}.asSheet())
            case .ModelsSheet:
                var source = AISource(provider: .claude, name: "Claude", isReady: true)
                source.models = (0..<(isLong ? 40 : 2)).map {
                    AISource.Model(id: "\($0)", name: isLong ? "\(long) \($0)" : "Model \($0)", isDefault: $0 == 0)
                }
                center.shared.reported = [source]
                return AnyView(Nua.ModelsSheet(center: center, id: source.id) {}.asSheet())
            case .AddModel: return AnyView(Nua.AddModel(center: center) {}.asSheet())
            case .TidyReview:
                _ = try await center.open()
                if isLong, center.memory.tidied.questions.isEmpty {
                    for text in ["Prefers \(long)", "Again \(long)", "Lives in Bandung", "Lives in Medan"] {
                        try #require(await center.memory.add(text))
                    }
                    try await ai.will(.say(#"{"changes":[{"from":[1,2],"to":"Prefers window seats"}],"conflicts":[[3,4]]}"#))
                    await center.look()
                    await center.memory.tidy()
                }
                return AnyView(Nua.TidyReview(memory: center.memory) {}.asSheet())
            case .RoutineEditor:
                var plan = Routines.empty
                if isLong { (plan.title, plan.task, plan.sites) = (long, long, (1...9).map { "tides\($0).example" }) }
                return AnyView(Nua.RoutineEditor(routines: center.routines, draft: RoutineDraft(plan: plan)) {})
            case .FilmSaveSheet:
                let model = ReplayModel(chat: "a", profile: "b", replays: center.shared.replays) { throw Missing(what: "a core") }
                model.player.show(
                    FilmReel(
                        (0..<(isLong ? 40 : 1)).map {
                            ReplayFrame(id: "\($0)", title: isLong ? long : "Read the page", kind: .read, site: "a.example")
                        }))
                return AnyView(Nua.FilmSaveSheet(shell: shell, model: model))
            case .SettingsAbout: return AnyView(Nua.SettingsAbout(text: isLong ? "\(long). \(long). \(long)." : "It is new."))
            case .TabPreview:
                let id = shell.store.open(
                    try #require(URL(string: "https://a.example/\(isLong ? Self.word : "")")), from: .keyboard)
                await window.rest()
                return AnyView(Nua.TabPreview(shell: shell, tab: try #require(shell.store.tabs[id])))
            case .DraftPreview:
                let text = Array(repeating: "A line of a file", count: isLong ? 200 : 2).joined(separator: "\n")
                return AnyView(
                    Nua.DraftPreview(
                        draft: Draft(
                            name: isLong ? "\(long).txt" : "tides.txt", content: .text(text), size: text.utf8.count,
                            mime: "text/plain"), look: .text(text)))
            case .ExtensionList:
                engine.pretend.buttons = (0..<(isLong ? 20 : 2)).map {
                    ExtensionButton(
                        id: "\($0)", name: isLong ? "\(long) \($0)" : "Notes \($0)", tooltip: "", isEnabled: true, icon: nil,
                        hasPanel: true, access: .readsAll)
                }
                shell.extensions.attach(to: window)
                return AnyView(Nua.ExtensionList(shell: shell))
            case .ActivityList:
                steps.all = (0..<(isLong ? 40 : 3)).map(step)
                return AnyView(Following(steps: steps))
            case .OutsideCard:
                let ask = OutsideAsk(app: "a", name: isLong ? long : "Helper", program: program(isLong))
                return AnyView(Nua.OutsideCard(ask: ask, profiles: profiles(isLong)) { _, _ in })
            case .TerminalCard:
                return AnyView(Nua.TerminalCard(program: program(isLong), profiles: profiles(isLong)) { _ in })
            }
        }

        private struct Missing: Error, CustomStringConvertible {
            let what: String
            var description: String { "missing: \(what)" }
        }

        /// The list goes on while AI works.
        private struct Following: View {
            let steps: Steps
            var body: some View { ActivityList(steps: steps.all) { _ in } }
        }

        // MARK: Opening them

        private struct Opened {
            let window: NSWindow
            let witness: Witness
            let close: () -> Void
            var seen: String { "wants \(witness.wants) in a window of \(window.frame.height)" }
        }

        private func open(_ view: some View, _ kind: Dialog.Kind) async throws -> Opened {
            let witness = Witness(), before = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
            let dressed = witness.looking(at: view).environment(shell.motion).ruledRing().themed(shell.space.look)
            func new() -> NSWindow? {
                window.attachedSheet
                    ?? NSApp.windows.first {
                        $0.isVisible && $0 !== window && !before.contains($0.windowNumber) && witness.has > 0
                    }
            }
            let close: () -> Void
            switch kind {
            case .card:
                let sheet = CardWindow(
                    over: window, motion: shell.motion, ground: Theme.surface.ns(shell.space.look.live), dressed)
                window.beginSheet(sheet) { _ in }
                close = { [window] in window.endSheet(sheet) }
            case .panel:
                outside.show(dressed) {}
                close = { [outside] in outside.hide() }
            case .sheet, .popover:
                // The place it opens from has the look of the window, as every place in the app.
                let host = NSHostingView(
                    rootView: Opener(kind: kind, view: witness.looking(at: view)).environment(shell.motion).ruledRing()
                        .themed(shell.space.look))
                host.frame = CGRect(x: 360, y: window.contentLayoutRect.height - 60, width: 40, height: 40)
                window.contentView?.addSubview(host)
                close = { host.removeFromSuperview() }
            }
            try await until("it opens") { new() != nil && witness.has > 0 }
            return Opened(window: try #require(new()), witness: witness, close: close)
        }

        private func close(_ opened: Opened) async throws {
            opened.close()
            try await until("it is closed") { window.attachedSheet == nil && !opened.window.isVisible }
        }

        /// It is as high as it wants to be, or as high as there is room.
        private func isWhole(_ opened: Opened, _ kind: Dialog.Kind) -> Bool {
            let wants = opened.witness.wants, has = opened.window.frame.height
            return switch kind {
            case .card: has >= min(wants, max(CardWindow.least, window.contentLayoutRect.height - 16).rounded(.down)) - 1
            // macOS lets one with a list be about three quarters as high as the window it hangs on.
            case .sheet: has >= min(wants, window.frame.height * 0.75) - 1
            // Its arrow, and the bar with the button that closes it.
            case .popover: has >= wants + 25
            case .panel: has >= wants + 27
            }
        }

        private func speak(_ language: String) throws {
            let file = sourceFile().appending(path: "../../../Languages/\(language).json").standardized
            Language.current = language == "en" ? .english : try Language(code: language, file: Data(contentsOf: file))
        }

        // MARK: What holds for all of them

        @Test(arguments: Dialog.allCases)
        func `a dialog shows all of itself as the app opens it`(dialog: Dialog) async throws {
            let before = Language.current
            CutOffMeter.isOn = true
            defer { (CutOffMeter.isOn, Language.current) = (false, before) }
            for (isLong, isLarge, language) in [
                (false, true, "en"), (true, false, "en"), (false, false, "id"), (true, true, "id"),
            ] {
                try speak(language)
                window.setContentSize(isLarge ? CGSize(width: 1200, height: 800) : window.contentMinSize)
                let opened = try await open(try await make(dialog, isLong), dialog.kind), sheet = opened.window
                let what: Comment = "\(dialog), \(isLong ? "long" : "short"), \(isLarge ? "large" : "small") window, \(language)"
                try await until("it has its height, \(what)", seconds: 4, sees: { opened.seen }) {
                    isWhole(opened, dialog.kind)
                }
                let view = try #require(sheet.contentView)
                let tree = await AccessibilityTree.settled(view)
                if let folder = ProcessInfo.processInfo.environment["NUA_TREES"] {
                    let picture = Camera.picture(of: sheet.windowNumber).map(NSBitmapImageRep.init(cgImage:))
                    try? picture?.representation(using: .png, properties: [:])?.write(
                        to: URL(filePath: "\(folder)/\(dialog)-\(isLong ? "long" : "short")-\(language).png"))
                }
                check(tree, in: view, isLong: isLong, what)
                try await close(opened)
            }
            await shell.profile.end()
            window.orderOut(nil)
            shell.shutDown()
        }

        private func check(_ tree: AccessibilityTree, in view: NSView, isLong: Bool, _ what: Comment) {
            guard let sheet = view.window else { return }
            for list in scrolls(in: view) {
                let hidden = (list.documentView?.frame.height ?? 0) - list.contentView.bounds.height
                #expect(hidden < 1 || list.frame.height > 60, "a list is left with \(list.frame.height), \(what)")
            }
            #expect(CutOffMeter.count(in: view) > 0, "no words were measured, \(what)")
            #expect(
                scrolls(in: view).isEmpty || tree.items.contains { $0.role == "ScrollArea" },
                "the list is not in the tree, \(what)")
            let place = sheet.frame.insetBy(dx: -1, dy: -1)
            let fixed = outsideLists(tree).filter { AccessibilityTree.controls.contains($0.role) }
            for item in fixed where item.frame.width > 0 {
                #expect(place.contains(item.frame), "“\(item.name)” runs over the edge, \(what): \(item.frame) in \(place)")
            }
            // The buttons at the end: in one line, one height, and each with its words.
            let buttons = fixed.filter { $0.role == "Button" && $0.frame.height > 20 && $0.frame.height < 40 }
            let last = buttons.min { $0.frame.midY < $1.frame.midY }
            let row = buttons.filter { abs($0.frame.midY - (last?.frame.midY ?? 0)) < 12 }
            if let last {
                for button in row {
                    #expect(
                        abs(button.frame.midY - last.frame.midY) < 1 && abs(button.frame.height - last.frame.height) < 1,
                        "“\(button.name)” is not in line with “\(last.name)”, \(what)")
                }
            }
            for cut in CutOffMeter.cuts(in: view) {
                let name = tree.items.last { $0.frame.insetBy(dx: -2, dy: -2).contains(cut) && !$0.name.isEmpty }?.name ?? "?"
                // A name that a person gave may end in dots. Our own words may not.
                let isOurs = !isLong || row.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(cut) }
                #expect(!isOurs, "the words of “\(name)” are cut, \(what): \(cut)")
            }
        }

        /// What stands in a list can be scrolled to, so it may be beyond the edge.
        private func outsideLists(_ tree: AccessibilityTree) -> [AccessibilityTree.Item] {
            var list: Int?
            return tree.items.filter { item in
                if let depth = list, item.depth <= depth { list = nil }
                if list == nil, item.role == "ScrollArea" { list = item.depth }
                return list == nil
            }
        }

        private func scrolls(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
        }

        @Test func `words that are cut are noticed, also in a list`() async throws {
            CutOffMeter.isOn = true
            defer { CutOffMeter.isOn = false }
            let list = FadingScroll(upTo: 200) { Text(Self.sentence).words(13).lineLimit(1) }.frame(width: 120)
            for kind in [Dialog.Kind.sheet, .popover] {
                let opened = try await open(list, kind), view = try #require(opened.window.contentView)
                try await until("they are noticed in a \(kind)") { CutOffMeter.cuts(in: view).count == 1 }
                try await close(opened)
            }
            window.orderOut(nil)
            shell.shutDown()
        }

        // MARK: What changes while it is open

        @Test(arguments: [Dialog.Kind.card, .sheet, .popover, .panel])
        func `a dialog grows and shrinks with what is in it`(kind: Dialog.Kind) async throws {
            steps.all = (0..<3).map(step)
            let opened = try await open(Following(steps: steps), kind)
            for count in [3, 1, 6, 40, 2] {
                steps.all = (0..<count).map(step)
                await opened.window.rest()
                try await until("\(count) steps", seconds: 4, sees: { opened.seen }) {
                    opened.witness.wants > 60 && isWhole(opened, kind)
                }
                #expect(opened.window.frame.height < opened.witness.wants + 60, "no empty room below, \(count) steps")
            }
            try await close(opened)
            window.orderOut(nil)
            shell.shutDown()
        }

        // MARK: None is forgotten

        /// Windows that the source makes in another way than with `.sheet` and `.popover`, and who looks after them.
        private static let windows = [
            "CardWindow.swift": "the window of every card",
            "BrowserWindow.swift": "the browser window itself, and `showCard`",
            "QuietWindow.swift": "a kind of window",
            "ProblemsSheet.swift": "ProblemsSheet",
            "OutsideCard.swift": "OutsideCard, TerminalCard",
            "AppDelegate.swift": "the library and routines, pages in a window that the person sizes",
            "ExtensionButtons.swift": "a page of an extension, which the engine sizes",
            "FloatingVideo.swift": "a video, which fills it",
            "HeldPage.swift": "a page, which fills it",
        ]

        @Test func `every dialog is tested`() throws {
            let sources = sourceFile().deletingLastPathComponent().appending(path: "../../Sources/Nua").standardized
            let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            var found: Set<String> = []
            for case let file as URL in files where file.pathExtension == "swift" {
                guard !file.path.contains("/Development/") else { continue }
                let name = file.lastPathComponent, words = try String(contentsOf: file, encoding: .utf8)
                for opening in words.matches(of: #/\.(?:sheet|popover)\((?:item|isPresented):|\bshowCard(?=\(\{| \{)/#) {
                    // The first view after the brace is what it shows.
                    let rest = words[opening.range.upperBound...].prefix(600)
                    guard let brace = rest.firstRange(of: #/\) ?\{|^\(?\ ?\{| \{ /#),
                        let view = rest[brace.upperBound...].firstMatch(of: #/\b([A-Z]\w+)\(/#)?.1
                    else { continue }
                    #expect(
                        Dialog(rawValue: String(view)) != nil,
                        "\(name) opens \(view). Add it to `Dialog` in DialogTests, so that it is opened in a test.")
                    found.insert(String(view))
                }
                if words.contains(#/\b(?:NSPanel|NSPopover|NSWindow|CardWindow|ThemedWindow)\(|class \w+: NS(?:Panel|Window)\b/#)
                {
                    #expect(
                        Self.windows[name] != nil,
                        "\(name) makes a window. Open what is in it in DialogTests, and name it in `windows` there.")
                }
            }
            let byHand: Set = ["ProblemsSheet", "OutsideCard", "TerminalCard"]
            #expect(found.union(byHand) == Set(Dialog.allCases.map(\.rawValue)), "what the test looks for is not there any more")
        }
    }
}
