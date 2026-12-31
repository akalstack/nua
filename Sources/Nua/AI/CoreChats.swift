import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// What AI does with a tab right now, for its mark.
enum AgentMark: Equatable {
    case working, needsAnswer, paused

    /// A folded group shows the most important one of its tabs.
    var weight: Int {
        switch self {
        case .needsAnswer: 2
        case .working: 1
        case .paused: 0
        }
    }

    /// Instead of the drawn marks, for people who cannot rely on color or need more contrast.
    var symbol: String {
        switch self {
        case .working: "ellipsis.circle"
        case .needsAnswer: "questionmark.circle.fill"
        case .paused: "pause.circle"
        }
    }

    var label: String {
        switch self {
        case .working: say("AI is using this tab")
        case .needsAnswer: say("AI needs an answer")
        case .paused: say("AI is paused here")
        }
    }
}

/// What a question comes with.
struct Question {
    var text: String
    var tabs: [TabID] = []
    var drafts: [Draft] = []
    var ai: AiChoice?
    var mode: Mode?
    /// Where the person gave Full access, for this task.
    var fullAccess: [String] = []
    /// Connectors for a new chat.
    var connectors: [String] = []
    /// What AI follows. It stays on the skill's sites until it is done.
    var skill: SkillItem?
    /// How the skill reaches the services it works with. These are the only ones it may use.
    var routes: [SkillRoute] = []
    /// The first page of the skill's site, when no tab has one.
    var opens: URL?
    /// Waits until AI is done. Otherwise it joins at the next step.
    var waits = false
    /// The card in which it was chosen. Such words are the card's, and open nothing.
    var card: String?
}

/// The chats of the AI core, as the interface sees them. The core owns them; here is only how they look.
final class CoreChats {
    unowned let controller: ChatController
    unowned let host: ProfileAI
    let center: AICenter
    var hands: BrowserHands { center.hands }
    private var transcripts: [ChatID: Transcript] = [:]
    private var infos: [ChatID: CoreChat] = [:]
    /// The first question of a new chat is on screen before the core gave it a name.
    private var coreIDs: [ChatID: String] = [:]
    private var appIDs: [String: ChatID] = [:]
    private var sending: [ChatID: Task<Void, Never>] = [:]
    /// Choices on their way to the core. A question waits for those made before it.
    private var changing: [ChatID: Task<Void, Never>] = [:]

    init(controller: ChatController, host: ProfileAI, center: AICenter) {
        self.controller = controller
        self.host = host
        self.center = center
        center.heard = { [weak self] in self?.heard($0, $1) }
    }

    // MARK: Names

    func core(_ id: ChatID) -> String? { coreIDs[id] }
    func lastQuestion(of id: ChatID) -> String? { transcripts[id]?.lastQuestion }
    func app(_ core: String) -> ChatID? { appIDs[core] }

    private func connect(_ id: ChatID, _ core: String) {
        coreIDs[id] = core
        appIDs[core] = id
    }

    /// The core made a chat for a question. The list, or news of the chat, can bring it here before this name does. Then it
    /// is here twice, and the one with the question stays.
    func name(_ id: ChatID, _ core: String) {
        if let twin = appIDs[core], twin != id {
            coreIDs[twin] = nil
            transcripts[twin] = nil
            infos[twin] = nil
            unread.remove(twin)
            controller.forget(twin)
        }
        connect(id, core)
    }

    func isWorking(_ core: String) -> Bool { app(core).flatMap { transcripts[$0]?.isWorking } ?? false }
    func title(of core: String) -> String? { app(core).flatMap { controller.book[$0]?.title } }
    func isPaused(_ core: String) -> Bool { app(core).flatMap { transcripts[$0]?.isPaused } ?? false }

    // MARK: The list

    /// The chats on the disk. Their words are read when one is opened.
    func load() async {
        guard let engine = try? await center.open() else { return }
        await center.removePassingChats(engine)
        guard let all = try? await engine.chats() else { return }
        let files = center.shared.replays.files, ids = Set(all.map(\.id)), profile = host.id
        Task { await files?.tidy(now: .now, chats: [profile: ids]) }
        var chats: [SelancarCore.Chat] = [], ais: [(ChatID, AIChoice)] = []
        for summary in all where appIDs[summary.id] == nil && !gone.contains(summary.id) {
            let id = ChatID(summary.id)
            connect(id, summary.id)
            if summary.routine != nil { controller.keepApart(id) }
            if let app = summary.outside { controller.setOutside(id, app) }
            chats.append(
                SelancarCore.Chat(
                    id: id, title: summary.title.isEmpty ? say("Chat") : summary.title, startedAt: Self.date(summary.createdAt),
                    updatedAt: Self.date(summary.updatedAt)))
            ais.append((id, summary.ai))
        }
        controller.put(chats)
        for (id, ai) in ais { controller.models[id]?.ai = ai }
        hasLoaded = true
        for core in early { if let id = appIDs[core] { open(id) } else { _ = adopt(core) } }
        early = []
        await moveOldTabs(engine, all.map(\.id))
        for shell in host.visible {
            controller.takeTabs(in: shell)
            returnUnsent(in: shell)
        }
        await controller.forgetClosedOfGoneChats()
        if let look = host.visible.first?.look { await controller.closeUnused(hours: look.taskTabHours) }
    }
    private(set) var hasLoaded = false
    /// Chats with news from before that.
    private var early: Set<String> = []

    /// Before tasks had tabs of their own, what AI opened lay in the list, in a group. Later it still got there when AI was
    /// turned off or its chat was gone. The chats know which these were, so each file is put right once. One the person
    /// pinned, looked at or moved stays theirs, and so does what is not clear.
    private func moveOldTabs(_ engine: Engine, _ chats: [String]) async {
        let old = host.visible.filter { $0.store.tabs.isFromBeforeTasks || $0.store.tabs.mayHaveLeaked }
        guard !old.isEmpty else { return }
        for core in chats {
            // Nothing is left to look for.
            guard old.contains(where: { !$0.store.tabs.regular.isEmpty }) else { break }
            guard let chat = try? await engine.chat(chat: core) else { continue }
            let ids = Set(chat.aiTabs.compactMap(TabID.init(text:)))
            guard !ids.isEmpty else { continue }
            for shell in old {
                let store = shell.store
                let mine =
                    store.tabs.isFromBeforeTasks
                    ? store.tabs.regular.filter { ids.contains($0.id) && $0.id != store.tabs.activeID }.map(\.id)
                    // The answer was still written while the last page was looked at.
                    : store.tabs.leaked(
                        opened: ids, title: chat.title, before: Self.date(chat.updatedAt).addingTimeInterval(60))
                guard !mine.isEmpty else { continue }
                let groups = Set(mine.compactMap { store.tabs[$0]?.groupID })
                store.arrange(from: .keyboard) { list in
                    list.setAside(mine, for: core)
                    // A group of one tab was only there because of the task.
                    for group in groups where list.tabs(in: group).count == 1 { list.ungroup(group) }
                }
            }
        }
        for shell in old { shell.store.arrange(from: .keyboard) { $0.didMoveTasks() } }
    }

    /// After a restart, a message that was not sent goes back to its chat.
    func returnUnsent(in shell: ShellModel) {
        guard hasLoaded else { return }
        for tab in shell.store.tabs.all {
            guard let model = shell.store.models[tab.id], let core = model.input.returnsTo else { continue }
            model.input.returnsTo = nil
            guard let id = appIDs[core], controller.owners[tab.id] == nil, !controller.owners.values.contains(id) else {
                continue
            }
            shell.returnToChat(id, in: model)
        }
    }

    /// A run of a routine or another app began a chat of its own. Which of them it is comes with its first news.
    private func adopt(_ core: String) -> ChatID? {
        guard !gone.contains(core) else { return nil }
        let id = ChatID(core)
        connect(id, core)
        controller.keepApart(id)
        transcripts[id] = Transcript()
        controller.put(
            SelancarCore.Chat(id: id, title: say("Routine"), startedAt: .now, updatedAt: .now))
        Task { [host, controller] in
            defer { keep(host, controller) }
            await refresh(id)
        }
        return id
    }
    /// Only a chat that works does something in the browser.
    func meet(_ core: String) async {
        if appIDs[core] == nil, let id = adopt(core) { transcripts[id]?.begin() }
        // Its group of tabs needs the name.
        if let id = appIDs[core], infos[id] == nil, controller.isOfRoutine(id) { await refresh(id) }
        // Another app went on after a pause, and its first step can be quicker than the news of it.
        if let id = appIDs[core], controller.outside[id] != nil, transcripts[id]?.isWorking == false {
            await refresh(id)
            if infos[id]?.working == true { transcripts[id]?.begin() }
        }
    }

    /// Chats that were deleted. A late word from one does not bring it back.
    private var gone: Set<String> = []

    /// The chat of a run, also when it is not on screen yet.
    func chatOfRun(_ core: String) -> ChatID? {
        if let id = appIDs[core] { return id }
        guard let id = adopt(core) else { return nil }
        // What it said so far is on the disk.
        transcripts[id] = nil
        return id
    }

    /// Chats that could not be read. They say so, and are tried again whenever they are opened.
    private var unread: Set<ChatID> = []
    private var reading: Set<ChatID> = []

    /// Reads a chat when it comes into view for the first time.
    func open(_ id: ChatID) {
        guard transcripts[id] == nil || unread.contains(id), let core = coreIDs[id], reading.insert(id).inserted else { return }
        Task { [host, controller] in
            defer { keep(host, controller) }
            defer { reading.remove(id) }
            do {
                let chat = try await center.open().chat(chat: core)
                let transcript = await Self.read(chat)
                // Something may have been asked meanwhile, or it was deleted.
                guard coreIDs[id] == core, transcripts[id] == nil || unread.contains(id) else { return }
                unread.remove(id)
                transcripts[id] = transcript
                take(chat, for: id)
            } catch {
                guard coreIDs[id] == core, transcripts[id] == nil || unread.contains(id), !(error is CancellationError) else {
                    return
                }
                var transcript = Transcript()
                transcript.fail(.failed(say("This chat could not be opened. \(AICenter.words(error))")), [.tryAgain])
                unread.insert(id)
                transcripts[id] = transcript
                show(id)
            }
        }
    }

    @concurrent nonisolated private static func read(_ chat: CoreChat) async -> Transcript { Transcript(chat) }

    // MARK: Asking

    /// - Parameter tab: Nil for a task without one. It works in tabs of its own then.
    /// - Parameter chat: One that goes on, whatever tab it has.
    /// - Parameter shell: The window it was asked in.
    @discardableResult
    func ask(_ question: Question, in tab: TabID?, of chat: ChatID? = nil, from shell: ShellModel? = nil) -> ChatID {
        var known = chat ?? tab.flatMap { controller.owners[$0] }
        // Nobody can write to another app here. The person's own AI answers, in a chat of its own.
        if let theirs = known, controller.outside[theirs] != nil || theirs == .fromAI {
            known = nil
            if let tab { controller.release(tab) }
        }
        let id = known ?? ChatID()
        if known == nil {
            controller.put(SelancarCore.Chat(id: id, title: Self.title(question), startedAt: .now, updatedAt: .now))
            if let tab { controller.attach(tab, to: id) }
            transcripts[id] = Transcript()
        }
        let isRunning = transcripts[id]?.isWorking == true
        // One that waits is no answer.
        if isRunning, !question.waits, let open = transcripts[id]?.question {
            // What is typed while AI asks something is the answer.
            if case .ask = open.kind, question.drafts.isEmpty, question.skill == nil, question.tabs.isEmpty {
                answerInWords(question.text, for: id)
                return id
            }
            // Words instead of a yes: not like this, but in another way.
            refuse(id)
        }
        let names = question.tabs.compactMap { host.tab($0)?.displayTitle }
        if !isRunning {
            transcripts[id, default: Transcript()].expect(
                question.text, tabs: names, files: question.drafts.map(\.name), skill: question.skill?.title)
            show(id)
        }
        let before = sending[id], choices = changing[id]
        sending[id] = Task { [host, controller, weak shell] in
            defer { keep(host, controller) }
            await before?.value
            await choices?.value
            do {
                try await send(question, to: id, from: tab, shell, isRunning: isRunning)
            } catch is CancellationError {
                transcripts[id]?.fail(.stopped, [])
                show(id)
            } catch let error as NobodyThere {
                transcripts[id]?.fail(.failed(error.words), [.settings])
                show(id)
            } catch {
                transcripts[id]?.fail(.failed(AICenter.words(error)), [.tryAgain, .otherAI])
                show(id)
            }
        }
        return id
    }

    private struct NobodyThere: Error { var words: String }

    private func send(_ question: Question, to id: ChatID, from tab: TabID?, _ shell: ShellModel?, isRunning: Bool) async throws {
        let engine = try await center.open()
        try Task.checkCancellation()
        let core: String
        if let known = coreIDs[id] {
            core = known
        } else {
            guard let ai = await center.readyChoice(question.ai) else {
                throw NobodyThere(
                    words:
                        say(
                            "No AI is ready yet. Install and sign in to an AI app, such as Claude Code or Codex, or add a model in Settings."
                        )
                )
            }
            try Task.checkCancellation()
            core = try await engine.newChat(ai: ai, mode: question.mode)
            name(id, core)
            controller.models[id]?.ai = ai
            if !question.connectors.isEmpty { try await engine.setConnectors(chat: core, ids: question.connectors) }
            if !question.fullAccess.isEmpty { try await engine.giveFullAccess(chat: core, sites: question.fullAccess) }
        }
        let asks = BrowserHands.Asks(
            toSee: PageWish.asksToSee(question.text) || question.skill != nil && question.opens != nil,
            isAboutOwnPage: PageWish.isAboutThisPage(question.text), isAnswer: question.card != nil)
        hands.begin(
            core, in: tab, from: shell, watches: tab.map { host.model($0)?.place.view != .page } ?? false, asks: asks)

        var tabs = question.tabs
        // It becomes the page the task begins with, before the person's own.
        if let url = question.opens {
            let page = try await hands.openPage(url, for: core)
            controller.follow(core, to: page, for: .looks)
            tabs.insert(page, at: 0)
        }
        var shared: [TabFacts] = []
        for tab in tabs { if let facts = try? await hands.tabFacts(tab) { shared.append(facts) } }
        var attachments: [Attachment] = []
        for draft in question.drafts where draft.problem == nil {
            attachments.append(try await engine.attach(chat: core, attachment: Attachments.forCore(draft)))
        }
        try Task.checkCancellation()
        if let card = question.card {
            try await engine.chooseInCard(chat: core, card: card, answer: question.text)
            return
        }
        try await engine.sendSkill(
            chat: core, text: question.text, attachments: attachments, skill: question.skill?.id,
            ways: question.routes.map(\.forCore), tabs: shared,
            delivery: question.waits ? .whenDone : .nextStep)
        if infos[id] == nil { await refresh(id) }
    }

    /// The person pressed a button of a card that was put together. What becomes of it comes back as a message.
    /// - Returns: Why it did not count.
    func press(
        _ button: Int, in card: String, of id: ChatID, seen changes: Int, entered: [String: [String]], tab: TabID?,
        _ shell: ShellModel
    ) async -> String? {
        guard let core = coreIDs[id] else { return say("This chat is not there any more") }
        do {
            let engine = try await center.open()
            hands.begin(
                core, in: tab, from: shell, watches: tab.map { host.model($0)?.place.view != .page } ?? false,
                asks: BrowserHands.Asks(isAnswer: true))
            _ = try await engine.pressInCard(
                chat: core, card: card, button: UInt32(clamping: button), changes: UInt32(clamping: changes),
                inputs: entered.map { MadeInput(key: $0.key, values: $0.value) })
            return nil
        } catch { return AICenter.words(error) }
    }

    private static func title(_ question: Question) -> String {
        let line =
            question.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? question.skill?.title ?? question.drafts
            .first?.name ?? say("Chat")
        let title = line.prefix(1).uppercased() + line.dropFirst()
        return title.count > 60 ? title.prefix(59) + "…" : title
    }

    // MARK: While it works

    func stop(_ id: ChatID) {
        sending[id]?.cancel()
        if let core = coreIDs[id] { center.engine?.stop(chat: core) }
    }

    /// Runs of routines and other apps are not stopped by hand here. The core ends them. It knows which runs to begin
    /// again, and an app that the person stopped would have to wait for them.
    func stopAll() { for (id, transcript) in transcripts where transcript.isWorking && !controller.worksAlone(id) { stop(id) } }

    /// The person clicked or typed where AI works.
    func pause(_ core: String) {
        guard isWorking(core), !isPaused(core) else { return }
        center.engine?.pause(chat: core)
    }

    /// One of several pages. AI goes on with the others.
    func pausePage(_ tab: TabID, of core: String) { center.engine?.pausePage(chat: core, tab: tab.text) }
    func goOnWithPage(_ tab: TabID, of core: String) { center.engine?.unpausePage(chat: core, tab: tab.text) }

    func goOn(_ id: ChatID) {
        guard let core = coreIDs[id] else { return }
        if infos[id]?.isHeld == true { return run(id) { try await $0.goOn(chat: core) } }
        if transcripts[id]?.isPaused == true || transcripts[id]?.isHeld == true {
            for tab in hands.works[core]?.paused ?? [] { hands.hold(tab, of: core, false) }
            return center.engine?.unpause(chat: core) ?? ()
        }
        run(id) { try await $0.goOn(chat: core) }
    }

    func answer(_ choice: Choice, for id: ChatID) {
        guard let core = coreIDs[id], let question = transcripts[id]?.question else { return }
        _ = center.engine?.answer(chat: core, question: question.id, choice: choice)
    }

    private func refuse(_ id: ChatID) {
        switch transcripts[id]?.question?.kind {
        case .approval, .skill, .words, .forms: answer(.dontAllow, for: id)
        case .ask, .yourTurn, .personCheck, .private, .signIn, .connector: turnDone(false, for: id)
        case nil: break
        }
    }

    /// The person's own words, or the options they chose.
    func answerInWords(_ words: String, for id: ChatID) {
        guard let core = coreIDs[id], let question = transcripts[id]?.question, !words.trimmed.isEmpty else { return }
        _ = center.engine?.answerInWords(chat: core, question: question.id, words: words)
    }

    /// The person did what the card asks for, or could not.
    func turnDone(_ isDone: Bool, for id: ChatID, note: String? = nil) {
        guard let core = coreIDs[id], let question = transcripts[id]?.question else { return }
        _ = center.engine?.turnDone(chat: core, question: question.id, done: isDone, note: note)
    }

    /// Straight from the card into the page.
    /// - Returns: Why it did not work. The card stays open then.
    func fillPrivately(_ text: String, for id: ChatID) async -> String? {
        guard let question = transcripts[id]?.question, case .private(let element, _, let site, _) = question.kind,
            let tab = question.tab.flatMap(TabID.init(text:))
        else { return say("The page changed. Press Cancel and ask again.") }
        do {
            try await hands.fillPrivately(text, element: element, in: tab, site: site)
            if transcripts[id]?.question?.id == question.id { turnDone(true, for: id) }
            return nil
        } catch BrowserError.NotPossible(let reason) {
            return reason
        } catch { return say("The page changed. Press Cancel and ask again.") }
    }

    /// The saved names for the card that is open. They go to the card and nowhere else.
    func logins(for id: ChatID) async -> [SavedLogin] {
        guard let question = transcripts[id]?.question, case .signIn(let host, _) = question.kind,
            let tab = question.tab.flatMap(TabID.init(text:))
        else { return [] }
        return await hands.logins(for: tab, host: host)
    }

    func scopes(for id: ChatID) -> [SignInForAI.Scope] {
        transcripts[id]?.question?.tab.flatMap(TabID.init(text:)).map { hands.scopes(for: $0) } ?? [.once]
    }

    /// The person chose one and how often. It ends the card, unless nothing was tried.
    /// - Returns: Why nothing was tried. The card stays open then.
    func signIn(_ login: SavedLogin, _ scope: SignInForAI.Scope, for id: ChatID) async -> String? {
        guard let core = coreIDs[id], let question = transcripts[id]?.question, case .signIn(let host, _) = question.kind,
            let tab = question.tab.flatMap(TabID.init(text:))
        else { return SignInProblem.changed.words }
        let problem = await hands.signIn(login, scope, in: tab, host: host, core) {
            transcripts[id]?.question?.id == question.id
        }
        if let problem, problem == .notThere || problem == .changed { return problem.words }
        if transcripts[id]?.question?.id == question.id { turnDone(problem == nil, for: id, note: problem?.words) }
        return nil
    }

    /// Adds it, signs in and tests it. What does not work is not kept.
    /// - Returns: Why it did not work.
    func setUpConnector(key: String, for id: ChatID) async -> String? {
        guard let question = transcripts[id]?.question,
            case .connector(let name, let address, _, _, _) = question.kind
        else { return nil }
        switch await center.connectors.setUp(name: name, address: address, key: key) {
        case .failure(let problem): return problem.words
        case .success(let connector):
            guard transcripts[id]?.question?.id == question.id else {
                center.connectors.remove(connector.id)
                return nil
            }
            setConnectors((controller.models[id]?.connectors ?? []) + [connector.id], for: id)
            let count = connector.tools.count
            turnDone(true, for: id, note: say(count, "It has 1 tool.", "It has \(count) tools."))
            return nil
        }
    }

    /// - Parameter title: As it stands on the button.
    func answer(_ title: String, for id: ChatID) {
        if case .ask = transcripts[id]?.question?.kind { return answerInWords(title, for: id) }
        guard let question = transcripts[id]?.question,
            let choice = question.choices.first(where: {
                Transcript.title($0, of: question.kind, Transcript.draft(question)) == title
            })
        else { return }
        answer(choice, for: id)
    }

    // MARK: Again

    func tryAgain(_ id: ChatID, with ai: AiChoice? = nil) {
        if unread.contains(id) { return open(id) }
        guard let core = coreIDs[id], let question = transcripts[id]?.lastQuestion else {
            // It never got to the core, so it is asked anew.
            guard
                let entry = controller.book[id]?.entries.last(where: { if case .question = $0.content { true } else { false } }),
                case .question(let text) = entry.content
            else { return }
            let skill = center.shared.skills.items(in: host.id).first { $0.title == entry.skill }
            ask(Question(text: text, ai: ai, skill: skill), in: controller.owners.first { $0.value == id }?.key, of: id)
            return
        }
        restart(id, question)
        run(id) { try await $0.tryAgain(chat: core, ai: ai) }
    }

    func edit(_ id: ChatID, _ text: String) {
        guard let core = coreIDs[id] else { return }
        restart(id, text)
        run(id) { try await $0.editLast(chat: core, text: text) }
    }

    private func restart(_ id: ChatID, _ question: String) {
        let skill = transcripts[id]?.lastSkill
        transcripts[id]?.rewind()
        transcripts[id]?.expect(question, tabs: [], files: [], skill: skill)
        show(id)
    }

    /// Something that can fail, with the reason in the chat.
    private func run(_ id: ChatID, _ body: @escaping (Engine) async throws -> Void) {
        Task { [host, controller] in
            defer { keep(host, controller) }
            do {
                try await body(try await center.open())
            } catch {
                transcripts[id]?.fail(.failed(AICenter.words(error)), [.tryAgain, .otherAI])
                show(id)
            }
        }
    }

    // MARK: The chat itself

    /// One after the other, and before the next question: what the person chose last is what holds for it. A chat that
    /// the core is only about to make is told as soon as it is there.
    private func change(_ id: ChatID, _ body: @escaping (Engine, String) async throws -> Void) {
        let before = changing[id], making = coreIDs[id] == nil ? sending[id] : nil
        changing[id] = Task { [host, controller] in
            defer { keep(host, controller) }
            await before?.value
            await making?.value
            guard let core = coreIDs[id], let engine = center.engine else { return }
            do { try await body(engine, core) } catch {
                transcripts[id]?.fail(.failed(AICenter.words(error)), [.tryAgain, .otherAI])
                show(id)
            }
        }
    }

    func setAI(_ ai: AiChoice, for id: ChatID) {
        controller.models[id]?.ai = ai
        change(id) { engine, core in try? await engine.setAi(chat: core, ai: ai) }
    }

    /// Earlier messages stayed on this Mac so far, and would now go online.
    func sendsOnline(_ ai: AiChoice, for id: ChatID) async -> Bool {
        guard let core = coreIDs[id] else { return false }
        return (try? await center.engine?.sendsChatOnline(chat: core, ai: ai)) ?? false
    }

    func setMode(_ mode: Mode, for id: ChatID) {
        controller.models[id]?.mode = mode
        controller.models[id]?.fullAccess = nil
        change(id) { engine, core in try? await engine.setMode(chat: core, mode: mode) }
    }

    func setConnectors(_ ids: [String], for id: ChatID) {
        controller.models[id]?.connectors = ids
        change(id) { engine, core in try? await engine.setConnectors(chat: core, ids: ids) }
    }

    func giveFullAccess(_ sites: [String], for id: ChatID) {
        change(id) { try await $0.giveFullAccess(chat: $1, sites: sites) }
    }

    func rename(_ id: ChatID, _ title: String) {
        guard let core = coreIDs[id] else { return }
        Task { [host, controller] in
            defer { keep(host, controller) }
            try? await center.engine?.renameChat(chat: core, title: title)
        }
    }

    /// A question without a chat. The list of chats may have been read just when it began.
    func leaveOut(_ core: String) {
        gone.insert(core)
        guard let id = appIDs.removeValue(forKey: core) else { return }
        coreIDs[id] = nil
        controller.forget(id)
    }

    struct Deleted {
        fileprivate var id: ChatID
        fileprivate var core: String
    }
    /// Deleted by the person, and still there in case they want it back. The disk forgets them at the latest when AI ends.
    private var deleted: Set<String> = []

    func hide(_ id: ChatID) -> Deleted? {
        sending[id]?.cancel()
        sending[id] = nil
        changing[id] = nil
        transcripts[id] = nil
        infos[id] = nil
        unread.remove(id)
        guard let core = coreIDs.removeValue(forKey: id) else { return nil }
        appIDs[core] = nil
        gone.insert(core)
        deleted.insert(core)
        return Deleted(id: id, core: core)
    }

    func bringBack(_ chat: Deleted) {
        guard deleted.remove(chat.core) != nil else { return }
        gone.remove(chat.core)
        connect(chat.id, chat.core)
        // It was stopped, so how it looks now is read from the core.
        open(chat.id)
    }

    func finish(_ chat: Deleted) {
        guard deleted.contains(chat.core) else { return }
        Task { [host, controller] in
            defer { keep(host, controller) }
            await finish(chat.core)
        }
    }

    /// Before the core ends.
    func finishDeleting() async { for core in deleted { await finish(core) } }

    private func finish(_ core: String) async {
        guard deleted.remove(core) != nil else { return }
        hands.forget(core)
        center.shared.replays.forget(core, in: host.id)
        try? await center.engine?.deleteChat(chat: core)
    }

    func activity(_ id: ChatID) async -> [CoreStep] {
        guard let core = coreIDs[id], let engine = try? await center.open() else { return [] }
        return (try? await engine.activity(chat: core)) ?? []
    }

    func undo(_ step: String, in id: ChatID) {
        guard let core = coreIDs[id] else { return }
        Task { [host, controller] in
            defer { keep(host, controller) }
            do { try await center.engine?.undo(chat: core, step: step) } catch {
                host.notify(Notice(text: say("This can no longer be undone")))
            }
        }
    }

    func undoAll(_ id: ChatID) async -> Int {
        guard let core = coreIDs[id] else { return 0 }
        return Int((try? await center.engine?.undoAll(chat: core)) ?? 0)
    }

    /// A page of the person, given to another app.
    func share(_ tab: TabID, _ isOn: Bool, with id: ChatID) {
        guard let core = coreIDs[id] else { return }
        Task { [host, controller] in
            defer { keep(host, controller) }
            if isOn {
                guard let facts = try? await hands.tabFacts(tab) else { return }
                try? await center.engine?.shareTabs(chat: core, tabs: [facts])
            } else {
                try? await center.engine?.unshareTab(chat: core, tab: tab.text)
            }
            await refresh(id)
        }
    }

    func shares(_ tab: TabID, with id: ChatID) -> Bool { infos[id]?.sharedTabs.contains(tab.text) == true }

    func didClose(_ tab: TabID) {
        hands.didClose(tab)
        for (id, info) in infos where info.sharedTabs.contains(tab.text) || info.aiTabs.contains(tab.text) {
            guard let core = coreIDs[id] else { continue }
            Task { [host, controller] in
                defer { keep(host, controller) }
                try? await center.engine?.unshareTab(chat: core, tab: tab.text)
            }
        }
    }

    // MARK: News and notes

    func tellsWhenDone(_ id: ChatID) -> Bool { coreIDs[id].map(hands.telling.contains) ?? false }

    func setTellsWhenDone(_ isOn: Bool, for id: ChatID) {
        guard let core = coreIDs[id] else { return }
        if isOn {
            hands.telling.insert(core)
            Task { await News.ask() }
        } else {
            hands.telling.remove(core)
        }
    }

    func openNote(_ path: String) {
        Task { [host, controller] in
            defer { keep(host, controller) }
            guard let file = (try? await center.engine?.noteFile(path: path)) ?? nil else {
                return host.notify(Notice(text: say("This note is not there any more")))
            }
            NSWorkspace.shared.open(URL(filePath: file))
        }
    }

    func question(of id: ChatID) -> CoreQuestion? { transcripts[id]?.question }
    func isRunning(_ id: ChatID) -> Bool { transcripts[id]?.isWorking ?? false }

    // MARK: Hearing

    private static func announce(_ words: String) { AccessibilityNotification.Announcement(words).post() }

    private func heard(_ core: String, _ events: [ChatEvent]) {
        // Until the list is read nobody knows whose chat it is, and taking it for a new one would leave it without its words.
        if !hasLoaded, appIDs[core] == nil {
            early.insert(core)
            return
        }
        guard let id = appIDs[core] ?? adopt(core), transcripts[id] != nil else { return }
        var needsReading = false, isOver = false, isDone = false
        for event in events {
            if transcripts[id]?.apply(event) == false { needsReading = true }
            switch event {
            case .changed: needsReading = true
            case .usage(let usage): if let ai = infos[id]?.ai ?? controller.models[id]?.ai { center.take(usage, for: ai) }
            case .messageAdded(let message) where message.unread: Self.announce(say("Sent. \(controller.whenRead(id))"))
            case .read: Self.announce(say("AI read your message"))
            case .ended(_, let ending):
                isOver = true
                isDone = ending == .done && !controller.isOfRoutine(id)
                if ending == .done { hands.offerMacros(after: core) }
                hands.didEnd(core)
                controller.didEnd(id, ending, tellsAlways: hands.telling.remove(core) != nil)
                if controller.isOfRoutine(id) { hands.closeTabs(ofRun: core) }
            case .question(let question):
                controller.checks.begin(question, of: id)
                controller.didAsk(id, question)
            // The answer may be one that Settings lists.
            case .questionClosed(let question):
                controller.checks.end(question)
                center.readRules()
            case .stepChanged(_, let step) where step.kind == .create && step.state != .running:
                center.shared.skills.readAgain()
                center.memory.readAgain()
            default: break
            }
        }
        show(id)
        controller.showPlace(of: core)
        if isDone, let entries = controller.models[id]?.entries, let again = DrawAgain.question(after: entries) {
            ask(Question(text: again), in: nil, of: id)
        }
        if needsReading || isOver {
            Task { [host, controller] in
                defer { keep(host, controller) }
                await refresh(id)
                if isOver, let chat = infos[id] { await center.compare(chat) }
            }
        }
    }

    /// The title, the AI and the permissions. After an answer also the words, in case one was missed.
    func refresh(_ id: ChatID) async {
        guard let core = coreIDs[id], let engine = try? await center.open(), let chat = try? await engine.chat(chat: core) else {
            return
        }
        guard coreIDs[id] == core else { return }
        take(chat, for: id)
    }

    private func take(_ chat: CoreChat, for id: ChatID) {
        let before = infos[id]?.waiting.count ?? 0
        infos[id] = chat
        if let app = chat.outside { controller.setOutside(id, app) }
        if chat.working, chat.waiting.count > before { Self.announce(say("Waits until AI is done")) }
        if let model = controller.models[id] {
            if model.ai != chat.ai { model.ai = chat.ai }
            if model.mode != chat.mode { model.mode = chat.mode }
            if model.fullAccess != chat.fullAccess { model.fullAccess = chat.fullAccess }
            if model.connectors != chat.connectors { model.connectors = chat.connectors }
        }
        // While words arrive, the events are newer than this.
        if !chat.working, transcripts[id]?.isWorking == false, transcripts[id]?.isExpecting == false {
            transcripts[id] = transcripts[id]?.renewed(from: chat)
        }
        show(id)
    }

    private func show(_ id: ChatID) {
        guard let transcript = transcripts[id] else { return }
        let info = infos[id]
        // Another app has no question of the person. Its work began with its own message.
        let asked =
            (transcript.messages.last { $0.author == .person } ?? transcript.messages.last).map { Self.date($0.at) } ?? .now
        let title = info?.title.isEmpty == false ? info!.title : controller.book[id]?.title ?? say("Chat")
        controller.models[id]?.setPaused(transcript.isPaused || transcript.isHeld || info?.isHeld == true)
        controller.put(
            SelancarCore.Chat(
                id: id, title: title, entries: transcript.entries, status: transcript.words,
                startedAt: transcript.isExpecting ? controller.book[id]?.startedAt ?? .now : asked,
                updatedAt: transcript.isWorking ? .now : info.map { Self.date($0.updatedAt) } ?? .now,
                waiting: info.map(Self.waiting) ?? WaitingList()))
    }

    private static func date(_ seconds: UInt64) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }
}

extension SkillRoute {
    fileprivate var forCore: SkillWay {
        let connector: String? = if case .connector(let id) = way { id } else { nil }
        return SkillWay(
            name: name, role: need.isRole ? need.title : "",
            kind: connector != nil ? .connector : isUsed ? .page : .missing, connector: connector,
            sites: isUsed ? service?.sites ?? [] : [],
            page: isUsed && service?.sites.isEmpty == false ? service?.start.absoluteString ?? "" : "")
    }
}
