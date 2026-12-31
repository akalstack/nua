import struct SelancarAI.OfOutside
import SelancarAssistant
import SelancarCore
import SelancarEngine
import QuartzCore
import SwiftUI

extension ChatID {
    /// The entry for pages AI opened whose chats are gone.
    static let fromAI = ChatID("from-ai")
}

/// What the interface shows about one chat. Separate values, so new words redraw only the last answer.
@Observable
final class ChatModel: Identifiable {
    let id: ChatID
    private(set) var title = ""
    /// Without the steps that are still running. The line that says what is happening shows those.
    private(set) var entries: [ChatEntry] = []
    /// The same entries, each question with everything that belongs to it.
    private(set) var turns: [ChatTurn] = []
    /// The newest message of the person, as long as AI had it in this run: it glides near the top, and what follows fills
    /// the room below it. Nil for a chat that was only opened.
    private(set) var lead: Int?
    private(set) var liveSteps: ChatEntry?
    private(set) var status: String?
    private(set) var startedAt = Date.now
    private(set) var isRunning = false
    private(set) var needsAnswer = false
    let folds = Folds()
    /// Who answers from the next question on. Nil for the demo.
    var ai: AIChoice?
    var mode = AIMode.auto
    var fullAccess: FullAccess?
    /// Ids of the connectors it may use.
    var connectors: [String] = []
    /// The person took over.
    private(set) var isPaused = false
    /// It ended, and nobody has looked at it since.
    private(set) var hasNews = false
    private(set) var updatedAt = Date.now
    /// Messages that go out when AI is done.
    private(set) var waiting = WaitingList()
    /// More than three are one line until the person opens it.
    var isWaitingOpen = false

    /// The row is at its new place before the core says so.
    func moveWaiting(_ id: String, to place: Int) { waiting.move(id, to: place) }

    var state: TaskItem.State {
        needsAnswer ? .needsAnswer : isPaused ? .paused : isRunning ? .working : hasNews ? .news : .past
    }

    func setNews(_ hasNews: Bool) { if self.hasNews != hasNews { self.hasNews = hasNews } }
    func setPaused(_ isPaused: Bool) { if self.isPaused != isPaused { self.isPaused = isPaused } }

    /// AI thinks, reads or acts, long enough to say so. Not while it writes: then the answer itself shows that it works.
    private(set) var showsWork = false
    /// What it does then. It stays as it was while its line fades out.
    private(set) var work = Work(words: say("Thinking"))

    struct Work: Equatable {
        var words: String
        var steps: ChatEntry?
    }

    @ObservationIgnored private var statusSetAt = 0.0
    @ObservationIgnored private var beginning: Task<Void, Never>?
    /// Work shorter than this shows no sign.
    static let quietWork = Duration.milliseconds(500)

    init(_ chat: Chat) {
        id = chat.id
        refresh(chat)
    }

    func refresh(_ chat: Chat) {
        var next = chat.entries
        var live: ChatEntry?
        if chat.isRunning, case .work(let steps) = next.last?.content, !steps.isSettled { live = next.removeLast() }
        if chat.isRunning, case .answer(let text) = next.last?.content {
            let words = String(text.wholeWords)
            if words.isEmpty { next.removeLast() } else { next[next.count - 1].content = .answer(words) }
        }
        if title != chat.title { title = chat.title }
        if entries != next { take(next, isRunning: chat.isRunning) }
        if liveSteps != live { liveSteps = live }
        if startedAt != chat.startedAt { startedAt = chat.startedAt }
        if isRunning != chat.isRunning { isRunning = chat.isRunning }
        // The list sorts by it once the work is over.
        if !chat.isRunning, updatedAt != chat.updatedAt { updatedAt = chat.updatedAt }
        if chat.isRunning, hasNews { hasNews = false }
        if waiting != chat.waiting { waiting = chat.waiting }
        if isWaitingOpen, waiting.messages.count <= WaitingList.mostRows { isWaitingOpen = false }
        let needsAnswer = chat.openRequest != nil
        if self.needsAnswer != needsAnswer { self.needsAnswer = needsAnswer }
        // Many quick steps would make the line flicker. It names the newest one a few times a second.
        let now = CACurrentMediaTime()
        if status != chat.status, !chat.isRunning || needsAnswer || status == nil || now - statusSetAt > 0.3 {
            status = chat.status
            statusSetAt = now
        }
        refreshWork()
    }

    private func refreshWork() {
        let isWriting = status == Chat.writing
        guard isRunning, !needsAnswer, !(isWriting && liveSteps == nil && entries.last?.isAnswer == true) else {
            beginning?.cancel()
            beginning = nil
            if showsWork { showsWork = false }
            return
        }
        // The first word is still on its way, so the line stays as it is.
        let next = Work(words: isWriting ? work.words : status ?? work.words, steps: liveSteps)
        if work != next { work = next }
        guard !showsWork, beginning == nil else { return }
        beginning = Task { [weak self] in
            try? await Task.sleep(for: Self.quietWork)
            guard !Task.isCancelled, let self else { return }
            beginning = nil
            showsWork = true
        }
    }

    /// Something is not on screen yet.
    func isBehind(_ chat: Chat) -> Bool { status != chat.status }

    private func take(_ next: [ChatEntry], isRunning: Bool) {
        // The steps fold before the first line below them is there to be read, and never afterwards.
        if isRunning, let last = next.last, last.isAnswer, entries.last?.id != last.id, let steps = next.dropLast().last,
            case .work = steps.content
        {
            folds.close("group \(steps.id)")
        }
        // A chat that comes from the disk is there as a whole.
        let newest = next.last(where: \.isFromPerson)?.id
        if newest != entries.last(where: \.isFromPerson)?.id {
            let isOwn = next.last(where: \.isFromPerson)?.asksToDrawAgain == true
            lead = isRunning && !isOwn && (!entries.isEmpty || next.count <= 2) ? newest : nil
        }
        entries = next
        let new = ChatTurn.turns(of: next)
        if turns != new { turns = new }
    }
}

/// A question and everything until the next one.
nonisolated struct ChatTurn: Identifiable, Equatable {
    var entries: [ChatEntry]
    var id: Int { entries.first?.id ?? -1 }

    /// The last answer in it, to be copied.
    var answer: String? {
        entries.lazy.reversed().compactMap { if case .answer(let text) = $0.content { text } else { nil } }.first
    }

    static func turns(of entries: [ChatEntry]) -> [ChatTurn] {
        var turns: [ChatTurn] = []
        for entry in entries {
            if entry.isQuestion || turns.isEmpty {
                turns.append(ChatTurn(entries: [entry]))
            } else {
                turns[turns.count - 1].entries.append(entry)
            }
        }
        return turns
    }
}

nonisolated extension ChatEntry {
    var isAnswer: Bool { if case .answer = content { true } else { false } }
    var isQuestion: Bool { if case .question = content { true } else { false } }
    /// A question of AI that the person answered. The answer is a message like any other.
    var isAnswered: Bool {
        if case .request(let request) = content { request.kind.isOfAI && request.answer != nil } else { false }
    }
    var isFromPerson: Bool { isQuestion || isAnswered }
}

/// What the person opened in a transcript. It stays as they left it while more steps arrive.
@Observable
final class Folds {
    private(set) var open: Set<String> = []

    /// A moment in which the line that was clicked has to stay where it is, also at the end of a long chat.
    private(set) var isChanging = false
    @ObservationIgnored private var changes = 0

    func isOpen(_ name: String) -> Bool { open.contains(name) }

    /// Nobody clicked, so nothing in view may move for it.
    func open(quietly name: String) { open.insert(name) }
    func close(_ name: String) { if open.contains(name) { open.remove(name) } }

    func toggle(_ name: String) {
        isChanging = true
        changes += 1
        if open.remove(name) == nil { open.insert(name) }
        Task { [changes] in
            try? await Task.sleep(for: .milliseconds(600))
            if changes == self.changes { isChanging = false }
        }
    }
}

/// Where the pretend pointer is on a page.
@Observable
final class AgentPresence {
    var pointer: CGPoint?
    var target: CGRect?
    var deed: PointerDeed?
    /// How often it clicked.
    var clicks = 0
    /// What it points at is on this one, and on no other.
    var document: URL?
    /// The chat whose AI shows it.
    @ObservationIgnored var chat: ChatID?
}

/// All chats of a profile while AI chat is on, for every window of it. There are none of these while it is off.
@Observable
final class ChatController {
    private(set) var models: [ChatID: ChatModel] = [:]
    /// Which tabs belong to which chat, and the order of recent ones. Changes rarely.
    private(set) var owners: [TabID: ChatID] = [:]
    private(set) var recentIDs: [ChatID] = []
    private(set) var presences: [TabID: AgentPresence] = [:]
    /// The question that the arrow of a chat went to last, so it goes there once.
    @ObservationIgnored var askedAt: [ChatID: String] = [:]

    /// What AI does with each tab.
    private(set) var marks: [TabID: AgentMark] = [:]
    /// Which chat set which mark. A tab AI works in may belong to another chat or to none, such as a pinned one, and may get
    /// another chat meanwhile. So a mark goes with the chat that set it, and never with the owner of the tab.
    @ObservationIgnored private var marksOf: [ChatID: [TabID: AgentMark]] = [:]

    @ObservationIgnored private(set) var book: ChatBook
    @ObservationIgnored unowned let host: ProfileAI
    /// Tests of sites that wait for the person.
    @ObservationIgnored let checks: PersonChecks
    /// The real AI. Without it the demo answers, in development and tests.
    @ObservationIgnored private(set) var core: CoreChats?
    /// Where AI is in each running chat, when that is a page.
    private(set) var places: [ChatID: TabID] = [:]
    /// The pages of each running chat, in the order AI came to them.
    var taskPages: [ChatID: [TaskPage]] = [:]
    /// Looks again when a picture has rested long enough.
    @ObservationIgnored var looking: [ChatID: Task<Void, Never>] = [:]
    /// How the person dragged running tasks.
    var taskOrder: [ChatID] = []
    /// The chat whose work the view follows.
    var watchedID: ChatID?
    /// Rewritten text can go back to where it was selected.
    var replaces: [ChatID: TabID] = [:]
    /// The card that comes before AI acts on a page for the first time.
    @ObservationIgnored var firstActs = FirstActs.shared
    /// AI moves the view right now, so that is not the person leaving.
    @ObservationIgnored var isFollowing = false
    @ObservationIgnored private let makeAssistant: () -> any Assistant
    /// Made for the first question.
    @ObservationIgnored private(set) var assistant: (any Assistant)?
    @ObservationIgnored private var runs: [ChatID: Task<Void, Never>] = [:]
    @ObservationIgnored private var waiting: [ChatID: [AssistantEvent]] = [:]
    @ObservationIgnored private var answers: [ChatID: CheckedContinuation<String, any Error>] = [:]
    @ObservationIgnored private var clock: Task<Void, Never>?
    /// Small pictures of pages for the newest steps.
    private(set) var pictures: [StepID: NSImage] = [:]
    @ObservationIgnored private var pictureOrder: [StepID] = []

    init(book: ChatBook, host: ProfileAI, center: AICenter? = nil, makeAssistant: @escaping () -> any Assistant) {
        checks = PersonChecks(host: host)
        self.book = book
        self.host = host
        self.makeAssistant = makeAssistant
        core = center.map { CoreChats(controller: self, host: host, center: $0) }
        for chat in book.chats { models[chat.id] = ChatModel(chat) }
        recentIDs = book.recent.map(\.id)
    }

    // MARK: Which chat

    func model(of tab: TabID?) -> ChatModel? { tab.flatMap { owners[$0] }.flatMap { models[$0] } }

    /// Newest first, without the ones a tab already shows.
    var closedChats: [ChatModel] {
        let open = Set(owners.values)
        return recentIDs.filter { !open.contains($0) }.compactMap { models[$0] }
    }

    var recentChats: [ChatModel] { recentIDs.compactMap { models[$0] } }

    func tabs(of chat: ChatID) -> Set<TabID> { book.tabs(of: chat) }

    func attach(_ tab: TabID, to chat: ChatID) {
        book.attach(tab, to: chat)
        takeOverOwners()
    }

    /// The tab gives up its chat, which stays in the history. With no tab left, nobody waits for the answer.
    func detach(_ tab: TabID) {
        guard let chat = book.chatID(of: tab) else { return }
        book.detach(tab)
        // A task that works there without owning it keeps its pointer.
        if presences[tab]?.chat == nil || presences[tab]?.chat == chat { presences[tab] = nil }
        // A routine or another app goes on, as nobody has to look at it.
        if book.tabs(of: chat).isEmpty, !worksAlone(chat) { stop(chat) }
        takeOverOwners()
    }

    /// The tab begins something new. What it had goes on without it, and stands in the list of tasks.
    func release(_ tab: TabID) {
        guard book.chatID(of: tab) != nil else { return }
        book.detach(tab)
        takeOverOwners()
    }

    func setPlace(_ tab: TabID?, of id: ChatID) { if places[id] != tab { places[id] = tab } }

    /// Every task and chat of the person. A run of a routine is among them while it works.
    var tasks: [TaskItem] {
        let runs = models.values.filter { $0.isRunning && !recentIDs.contains($0.id) }.sorted { $0.startedAt < $1.startedAt }
        return (runs + recentIDs.compactMap { models[$0] }).map { chat in
            TaskItem(id: chat.id, title: chat.title, state: chat.state, updatedAt: chat.updatedAt)
        }
    }

    /// What the AI button says about all of them. The window asks for it often, so titles, times and the order stay out of it.
    var sign: AssistantSign {
        AssistantSign(
            states: models.values.lazy.compactMap { chat in
                let state = chat.state
                return state != .past && (chat.isRunning || self.recentIDs.contains(chat.id)) ? state : nil
            })
    }

    /// Chats of routines. Their runs stand on the Routines page, not among the person's own chats.
    @ObservationIgnored private var ofRoutines: Set<ChatID> = []

    func keepApart(_ id: ChatID) { ofRoutines.insert(id) }
    func isOfRoutine(_ id: ChatID) -> Bool { ofRoutines.contains(id) }

    /// Chats in which another AI app works, such as Claude Code in a terminal. They are in the list like all others.
    private(set) var outside: [ChatID: OfOutside] = [:]

    func setOutside(_ id: ChatID, _ app: OfOutside) {
        guard outside[id] != app else { return }
        outside[id] = app
        // Until it was read, it could have been a run.
        if ofRoutines.remove(id) != nil { takeOverRecent() }
    }

    /// Nobody waits for it in the window, and it does not end with a tab.
    func worksAlone(_ id: ChatID) -> Bool { isOfRoutine(id) || outside[id] != nil }

    private func takeOverRecent() {
        let recent = book.recent.map(\.id).filter { !ofRoutines.contains($0) }
        if recentIDs != recent { recentIDs = recent }
    }

    private func takeOverOwners() {
        let next = Dictionary(
            uniqueKeysWithValues: host.allTabs.compactMap { tab in
                book.chatID(of: tab.id).map { (tab.id, $0) }
            })
        if owners != next { owners = next }
        takeOverRecent()
    }

    /// Tabs came or went in one of the windows.
    func tabsChanged() {
        if models[.fromAI] != nil { followLost() }
        takeOverOwners()
    }

    // MARK: Tabs of tasks

    /// What a tab says that it belongs to: the name the chat has on the disk.
    func task(of chat: ChatID) -> String { core?.core(chat) ?? chat.rawValue }
    func chat(ofTask task: String) -> ChatID? {
        if task == ChatID.fromAI.rawValue { return models[.fromAI] == nil ? nil : .fromAI }
        if let core { return core.app(task) }
        let id = ChatID(task)
        return models[id] == nil ? nil : id
    }

    /// Tabs AI opened for this chat that nobody took over, in their order.
    func openedTabs(of chat: ChatID) -> [TabID] {
        let task = task(of: chat)
        return host.shells.flatMap { $0.store.tabs.tabs(ofTask: task) }
    }

    /// The page a task is on now, or was on last.
    func page(ofTask chat: ChatID) -> TabID? { places[chat] ?? openedTabs(of: chat).last }

    /// The last page of a task that is over, when no tab has it any more.
    func closedPage(of chat: ChatID) -> URL? {
        guard models[chat]?.isRunning == false, let page = book[chat]?.lastPage else { return nil }
        return host.allTabs.contains { owners[$0.id] == chat && ($0.task != nil || $0.url == page) } ? nil : page
    }

    /// After a start, or when AI is on again, tabs of tasks find their chats. Those whose chat is gone are in one entry of the
    /// list of tasks, and never among the tabs of the person.
    func takeTabs(in shell: ShellModel) {
        guard core?.hasLoaded != false, !shell.store.tabs.ofTasks.isEmpty else { return }
        let lost = shell.store.tabs.ofTasks.filter { tab in
            // Those of a macro in a routine belong to no chat.
            tab.task.map { !RoutineMacros.isRun($0) && $0 != ChatID.fromAI.rawValue && chat(ofTask: $0) == nil } ?? true
        }
        if !lost.isEmpty { shell.store.arrange { $0.give(lost.map(\.id), to: ChatID.fromAI.rawValue) } }
        followLost()
        for tab in shell.store.tabs.ofTasks {
            if let id = tab.task.flatMap(chat(ofTask:)), owners[tab.id] == nil { book.attach(tab.id, to: id) }
        }
        takeOverOwners()
    }

    /// The entry for pages without a chat is there as long as there are some.
    private func followLost() {
        let lost = host.allTabs.filter { $0.task == ChatID.fromAI.rawValue }
        if lost.isEmpty {
            if models[.fromAI] != nil { forget(.fromAI) }
        } else if models[.fromAI] == nil {
            let last = lost.map(\.lastUsed).max() ?? .now
            put(
                Chat(
                    id: .fromAI, title: say("From AI"),
                    entries: [
                        ChatEntry(
                            id: 0,
                            content: .notice(say("AI opened these pages in chats that are gone. Keep what you still need.")))
                    ], startedAt: last, updatedAt: last))
        }
    }

    /// Before AI is off: its tabs stay with their tasks, out of sight and asleep. What the person looks at, hears or still
    /// waits for is theirs from now on.
    /// - Returns: The ones that wait, and what to call their groups in case the person wants them in the list.
    func putAway(in shell: ShellModel) -> (tabs: [TabID], names: [String: String]) {
        let store = shell.store, all = store.tabs.ofTasks.filter { $0.task.map { !RoutineMacros.isRun($0) } ?? true }
        let inView = store.tabs.split(of: store.tabs.activeID)?.panes ?? []
        let used = all.filter { $0.id == store.tabs.activeID || inView.contains($0.id) || shell.isUsedByPerson($0.id) }.map(\.id)
        if !used.isEmpty { store.arrange { $0.keep(used) } }
        let waiting = all.filter { !used.contains($0.id) }
        let guests = waiting.map(\.id).filter(store.tabs.isGuest)
        if !guests.isEmpty { store.arrange { for id in guests { $0.takeOut(id) } } }
        let tasks = Set(waiting.compactMap(\.task))
        let names = tasks.map { task in (task, chat(ofTask: task).map(shortName) ?? say("From AI")) }
        return (waiting.map(\.id), Dictionary(uniqueKeysWithValues: names))
    }

    /// The person has it from now on. Its chat stays with it.
    func keepTabs(_ tabs: [TabID], from origin: ActionOrigin) {
        for shell in host.visible {
            let mine = tabs.filter { shell.store.tabs[$0]?.task != nil }
            guard !mine.isEmpty else { continue }
            shell.store.arrange(from: origin) { $0.keep(mine) }
            // It is the person's now, so it is heard.
            for id in mine { shell.store.setMuted(false, id) }
            shell.settlePanel()
        }
    }

    /// The groups AI made of tabs have little room for a name.
    func shortName(of id: ChatID) -> String {
        let title = models[id]?.title ?? say("AI")
        guard title.count > 24 else { return title }
        let words = title.prefix(24).split(separator: " ")
        return words.dropLast(words.count > 1 ? 1 : 0).joined(separator: " ")
    }

    // MARK: What was typed and not sent

    fileprivate struct Left {
        var text: String
        var drafts: [Draft]
    }
    @ObservationIgnored private var unsent: [ChatID: Left] = [:]

    /// Its window closes. What waits in the input comes back with the chat.
    func keepUnsent(_ model: TabModel) {
        if let id = owners[model.id] { keepUnsent(model.input, of: id) }
    }

    func keepUnsent(_ input: InputModel, of id: ChatID) {
        input.endEditing()
        guard !input.text.isEmpty || !input.drafts.isEmpty else { return }
        unsent[id] = Left(text: input.text, drafts: input.drafts)
    }

    func returnUnsent(of id: ChatID, to input: InputModel) {
        guard let left = unsent.removeValue(forKey: id) else { return }
        input.text = [left.text, input.text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        input.drafts = left.drafts + input.drafts
    }

    // MARK: Asking and stopping

    func ask(_ question: Question, in tab: TabID) {
        if let core {
            core.ask(question, in: tab)
        } else {
            ask(question.text, sharing: question.tabs.compactMap(host.tab), in: tab)
        }
    }

    /// A task that has no tab of the person: a new one, or one that is open in the panel.
    func ask(_ question: Question, of chat: ChatID?, from shell: ShellModel) -> ChatID {
        if let core { return core.ask(question, in: nil, of: chat, from: shell) }
        return ask(question.text, sharing: question.tabs.compactMap(host.tab), in: nil, of: chat, near: shell.store.activeID)
    }

    /// The demo answers.
    @discardableResult
    private func ask(
        _ question: String, sharing shared: [BrowserTab], in tab: TabID?, of chat: ChatID? = nil, near place: TabID? = nil
    ) -> ChatID {
        let known = chat ?? tab.flatMap(book.chatID(of:))
        if let known, answers[known] != nil { answer(question, for: known); return known }
        if let known { end(known) }
        let id = book.ask(question, sharing: shared.map(\.displayTitle), in: tab, of: known)
        guard let tab = tab ?? place else { return id }
        if models[id] == nil { models[id] = ChatModel(book[id]!) }
        refresh(id)
        takeOverOwners()

        let assistant = assistant ?? makeAssistant()
        self.assistant = assistant
        let tools = TabTools(
            chat: id, tab: tab, sharedTabs: shared.map { SharedTab(title: $0.displayTitle, site: $0.url?.siteName ?? "") },
            controller: self, host: host)
        runs[id] = Task { [host] in
            defer { keep(host) }
            var failure: String?
            do {
                try await assistant.answer(question, tools: tools) { event in self.receive(event, for: id) }
            } catch let error as AssistantToolError {
                failure = Self.explanation(of: error)
            } catch is CancellationError {
                return
            } catch {
                failure = say("Something went wrong. Try again.")
            }
            guard !Task.isCancelled else { return }
            self.flush(id)
            self.runs[id] = nil
            self.book.update(id) { $0.finish(failure: failure, at: .now) }
            self.refresh(id)
            if !self.isLookedAt(id) { self.models[id]?.setNews(true) }
            self.setPlace(nil, of: id)
            self.hidePointers(of: id)
        }
        return id
    }

    func stop(_ id: ChatID) {
        if let core { return core.stop(id) }
        guard runs[id] != nil else { return }
        end(id)
        book.update(id) { $0.stop(at: .now) }
        refresh(id)
    }

    func stopAll() {
        core?.stopAll()
        for id in Array(runs.keys) { stop(id) }
    }

    /// How a chat of the core looks now.
    func put(_ chat: Chat) {
        let isNew = models[chat.id] == nil
        book.put(chat)
        if isNew { models[chat.id] = ChatModel(chat) } else { refresh(chat.id) }
        takeOverRecent()
    }

    /// The chats on the disk, all at once: sorting them again after each one took longer than reading them.
    func put(_ chats: [Chat]) {
        var next = models
        for chat in chats {
            book.put(chat)
            if let model = next[chat.id] { model.refresh(chat) } else { next[chat.id] = ChatModel(chat) }
        }
        models = next
        takeOverRecent()
    }

    /// What is needed to bring back a chat that was deleted.
    struct Deleted {
        fileprivate var chat: Chat
        fileprivate var task: String
        fileprivate var owners: Set<TabID>
        fileprivate var left: Left?
        fileprivate var isOfRoutine: Bool
        fileprivate var outside: OfOutside?
        fileprivate var core: CoreChats.Deleted?
        var id: ChatID { chat.id }
    }

    /// Out of sight at once, and gone only after `finish`. Its tabs are for whoever asks for it.
    func delete(_ id: ChatID) -> Deleted? {
        guard let chat = book[id] else { return nil }
        stop(id)
        for shell in host.visible { if let input = shell.taskInputs[id] { keepUnsent(input, of: id) } }
        let deleted = Deleted(
            chat: chat, task: task(of: id), owners: book.tabs(of: id), left: unsent[id], isOfRoutine: isOfRoutine(id),
            outside: outside[id],
            core: core?.hide(id))
        forget(id)
        return deleted
    }

    func bringBack(_ deleted: Deleted) {
        let id = deleted.id
        if deleted.isOfRoutine { keepApart(id) }
        if let app = deleted.outside { setOutside(id, app) }
        put(deleted.chat)
        for tab in deleted.owners where host.model(tab) != nil { book.attach(tab, to: id) }
        unsent[id] = deleted.left
        if let known = deleted.core { core?.bringBack(known) }
        for shell in host.shells { takeTabs(in: shell) }
        takeOverOwners()
    }

    func finish(_ deleted: Deleted) {
        forgetClosed(ofTask: deleted.task)
        if let known = deleted.core { core?.finish(known) }
    }

    /// Nothing here knows it any more.
    func forget(_ id: ChatID) {
        book.remove(id)
        models[id] = nil
        places[id] = nil
        setMarks([:], of: id)
        hidePointers(of: id)
        taskPages[id] = nil
        looking.removeValue(forKey: id)?.cancel()
        for shell in host.visible { shell.chatIsGone(id) }
        unsent[id] = nil
        ofRoutines.remove(id)
        takeOverOwners()
    }

    private func end(_ id: ChatID) {
        runs[id]?.cancel()
        runs[id] = nil
        answers.removeValue(forKey: id)?.resume(throwing: CancellationError())
        flush(id)
        setPlace(nil, of: id)
        hidePointers(of: id)
    }

    private static func explanation(of error: AssistantToolError) -> String {
        switch error {
        case .browsingIsOff: say("Stopped, because AI browsing was turned off.")
        case .tabIsClosed: say("Stopped, because the tab was closed.")
        case .couldNotLoad: say("The page could not be opened.")
        case .notFound(let text): say("“\(text)” is not on this page.")
        case .needsSignIn(let site): say("Stopped, because \(site) wants you to sign in first.")
        }
    }

    // MARK: Events

    /// Words arrive faster than the screen can show them, so they are taken over once per frame.
    private func receive(_ event: AssistantEvent, for id: ChatID) {
        let isFirst = waiting[id, default: []].isEmpty
        waiting[id, default: []].append(event)
        guard isFirst else { return }
        Task { [host] in
            defer { keep(host) }
            try? await Task.sleep(for: .milliseconds(8), tolerance: .zero)
            flush(id)
        }
    }

    private func flush(_ id: ChatID) {
        guard let events = waiting.removeValue(forKey: id), !events.isEmpty else { return }
        book.update(id) { chat in events.forEach { chat.apply($0, at: .now) } }
        refresh(id)
    }

    /// The transcript is on screen, in a window that is on screen.
    func isLookedAt(_ id: ChatID) -> Bool {
        host.visible.contains { shell in
            shell.chatID == id && (shell.view == .chat || shell.isAssistantOpen) && shell.isWindowVisible
        }
    }

    private func refresh(_ id: ChatID) {
        guard let chat = book[id], let model = models[id] else { return }
        model.refresh(chat)
        guard clock == nil, model.isBehind(chat) else { return }
        clock = Task { [host] in
            defer { keep(host) }
            await catchUp()
        }
    }

    /// Runs only while the status waits to change.
    private func catchUp() async {
        while true {
            try? await Task.sleep(for: .milliseconds(33), tolerance: .milliseconds(2))
            let behind = models.values.filter { model in book[model.id].map(model.isBehind) ?? false }
            if behind.isEmpty { break }
            for model in behind { if let chat = book[model.id] { model.refresh(chat) } }
        }
        clock = nil
    }

    // MARK: Questions and approvals

    /// Waits until the person answers, or until the task is stopped.
    fileprivate func request(_ request: ChatRequest, for id: ChatID) async throws -> String {
        flush(id)
        book.update(id) { $0.request(request, at: .now) }
        refresh(id)
        return try await withCheckedThrowingContinuation { answers[id] = $0 }
    }

    func answer(_ text: String, for id: ChatID) {
        if let core { return core.answer(text, for: id) }
        guard let waiting = answers.removeValue(forKey: id) else { return }
        book.update(id) { $0.answerRequest(text) }
        refresh(id)
        waiting.resume(returning: text)
    }

    // MARK: Pictures

    struct StepID: Hashable {
        var chat: ChatID
        var step: Int
    }

    /// Keeps a picture for the step that just ran. Only the newest twenty stay in memory.
    func keepPicture(_ picture: NSImage, for id: ChatID) {
        flush(id)
        guard let chat = book[id], case .work(let group) = chat.entries.last?.content,
            let step = group.steps.last(where: { !$0.action.isMinor })
        else { return }
        let key = StepID(chat: id, step: step.id)
        if pictures.updateValue(picture, forKey: key) == nil { pictureOrder.append(key) }
        if pictureOrder.count > 20 { pictures[pictureOrder.removeFirst()] = nil }
    }

    // MARK: Pointer

    func presence(of tab: TabID) -> AgentPresence {
        if let presence = presences[tab] { return presence }
        let presence = AgentPresence()
        presences[tab] = presence
        return presence
    }

    func hidePointers(of chat: ChatID) {
        let own = Set(book.tabs(of: chat))
        for (tab, presence) in presences where presence.chat == chat || presence.chat == nil && own.contains(tab) {
            presences[tab] = nil
        }
    }

    // MARK: Marks

    /// All marks of one task, in place of those it had. The marks of others stay.
    func setMarks(_ marks: [TabID: AgentMark], of chat: ChatID) {
        marksOf[chat] = marks.isEmpty ? nil : marks
        var all: [TabID: AgentMark] = [:]
        for own in marksOf.values { all.merge(own) { $0.weight >= $1.weight ? $0 : $1 } }
        if all != self.marks { withAnimation(host.motion.fade) { self.marks = all } }
    }

    func marks(of chat: ChatID) -> [TabID: AgentMark] { marksOf[chat] ?? [:] }

    /// The tab is closed, and nobody points at anything there any more.
    func forgetPlace(_ tab: TabID) {
        for (chat, marks) in marksOf where marks[tab] != nil { setMarks(marks.filter { $0.key != tab }, of: chat) }
        if presences[tab] != nil { presences[tab] = nil }
    }
}

/// What an assistant can do, tied to the chat it answers in and to the person's switches.
private final class TabTools: AssistantTools {
    private let chat: ChatID
    /// Where the page it works on is.
    private var tab: TabID
    private unowned let controller: ChatController
    private unowned let host: ProfileAI
    private var motion: MotionSettings { host.motion }
    /// The tab may be in another window by now.
    private var shell: ShellModel? { host.shell(of: tab) }

    let sharedTabs: [SharedTab]

    init(chat: ChatID, tab: TabID, sharedTabs: [SharedTab], controller: ChatController, host: ProfileAI) {
        self.chat = chat
        self.sharedTabs = sharedTabs
        self.tab = tab
        self.controller = controller
        self.host = host
    }

    var canBrowse: Bool { host.ai.isOn(.browsing) }

    func ask(_ request: ChatRequest) async throws -> String { try await controller.request(request, for: chat) }

    /// So a person can see later what the page looked like.
    private func keepPicture() async {
        guard let page = await host.model(tab)?.page?.engine.snapshot(), let small = await Picture.shrink(page, width: 480)
        else { return }
        controller.keepPicture(NSImage(cgImage: small, size: .zero), for: chat)
    }

    private func check() throws {
        try Task.checkCancellation()
        guard canBrowse else { throw AssistantToolError.browsingIsOff }
        guard host.model(tab) != nil else { throw AssistantToolError.tabIsClosed }
    }

    func show(_ url: URL) async throws {
        try check()
        guard let shell, let model = host.model(tab) else { return }
        let store = shell.store
        if model.place.isFromChat {
            // The page gets ready behind the transcript, so what slides in is not empty.
            store.load(url, in: tab)
            model.place.addPage()
            shell.didAddPage(to: tab)
            controller.setPlace(tab, of: chat)
        } else {
            // The person's own page stays. The new one opens beside it and shares the chat.
            let isInView = store.tabs.activeID == tab, isWatching = store.tabs[tab]?.task != nil
            let next = store.open(url, activate: false, opener: tab, task: controller.task(of: chat), from: .pointer)
            store.models[next]?.isPanelOpen = true
            controller.attach(next, to: chat)
            tab = next
            controller.setPlace(next, of: chat)
            // Beside a page of the person it stays behind. After that the view goes along with AI.
            if isInView, isWatching, shell.allowsSwitch { store.select(next, from: .pointer) }
        }
        try await waitUntilLoaded()
        await keepPicture()
        if host.model(tab)?.place.view == .chat { self.shell?.showPageForAI(in: tab) }
    }

    func openInBackground(_ url: URL) async throws {
        try check()
        guard let store = shell?.store else { return }
        let next = store.open(url, activate: false, opener: tab, task: controller.task(of: chat), from: .pointer)
        store.models[next]?.isPanelOpen = true
        controller.attach(next, to: chat)
        try await Task.sleep(for: .milliseconds(400))
    }

    func point(atHeading text: String) async throws {
        try await waitUntilLoaded()
        // An engine without page actions still opened the page. That is all it can show.
        guard let actions = host.model(tab)?.page?.engine as? any PageActions else { return }
        let values: [String: any Sendable] = ["text": text, "isLink": false, "isCalm": motion.effects == .reduced]
        guard let box = PageReader.box(try? await actions.run(PageScript.revealText, values)) else {
            throw AssistantToolError.notFound(text)
        }
        try check()
        glide(to: CGPoint(x: box.minX + min(box.width, 220) + 14, y: box.midY))
        await keepPicture()
    }

    func click(link text: String) async throws {
        try await waitUntilLoaded()
        guard let actions = host.model(tab)?.page?.engine as? any PageActions else { return }
        let values: [String: any Sendable] = ["text": text, "isLink": true, "isCalm": motion.effects == .reduced]
        guard let box = PageReader.box(try? await actions.run(PageScript.revealText, values)) else {
            throw AssistantToolError.notFound(text)
        }
        try check()
        let presence = controller.presence(of: tab)
        glide(to: CGPoint(x: box.midX, y: box.midY))
        presence.deed = .clicking
        try await Task.sleep(for: .milliseconds(450))
        presence.target = box
        try await Task.sleep(for: .milliseconds(550))
        presence.clicks += 1
        try await Task.sleep(for: .milliseconds(140))
        try check()
        guard (try? await actions.run(PageScript.clickText, ["text": text])) == "yes" else {
            throw AssistantToolError.notFound(text)
        }
        presence.target = nil
        try await Task.sleep(for: .milliseconds(250))
        try await waitUntilLoaded()
        await keepPicture()
    }

    private func glide(to point: CGPoint) {
        let presence = controller.presence(of: tab)
        (presence.document, presence.pointer) = (host.model(tab)?.page?.document, point)
    }

    private func waitUntilLoaded() async throws {
        let start = ContinuousClock.now
        repeat {
            try check()
            try await Task.sleep(for: .milliseconds(60))
            guard let page = host.model(tab)?.page else { throw AssistantToolError.tabIsClosed }
            if page.failure != nil { throw AssistantToolError.couldNotLoad }
            if !page.engine.state.isArriving { return }
        } while ContinuousClock.now - start < .seconds(8)
    }
}
