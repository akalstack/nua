import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// How the work of AI shows in the window: which tab it is in, its pointer, and whether the view goes along.
extension ChatController {
    private var hands: BrowserHands? { core?.center.hands }

    func isWorking(_ chat: String) -> Bool { core?.isWorking(chat) ?? false }
    func isPaused(_ chat: String) -> Bool { core?.isPaused(chat) ?? false }

    func isRunOfRoutine(_ chat: String) -> Bool { core?.app(chat).map(isOfRoutine) ?? false }

    func worksAlone(_ chat: String) -> Bool { core?.app(chat).map(worksAlone) ?? false }

    func home(of chat: String) -> TabID? {
        guard let id = core?.app(chat) else { return nil }
        let mine = host.allTabs.filter { owners[$0.id] == id }
        return (mine.first { $0.task == nil } ?? mine.first)?.id
    }

    func attach(_ tab: TabID, toCore chat: String) { if let id = core?.app(chat) { attach(tab, to: id) } }

    // MARK: Watching

    func isWatched(_ id: ChatID) -> Bool { core?.core(id).flatMap { hands?.works[$0]?.isWatched } ?? false }

    /// The view goes where AI is now, and stays with it.
    func watch(_ id: ChatID) {
        guard let chat = core?.core(id), let hands else { return }
        hands.change(chat) {
            $0.isWatched = true
            $0.view.didCome()
        }
        watchedID = id
        if let tab = hands.works[chat]?.current ?? hands.works[chat]?.home { go(to: tab) }
    }

    /// AI keeps working behind the person's back.
    func stopWatching() {
        watchedID = nil
        hands?.stopWatching()
    }

    /// AI goes on in this tab. The view follows only while someone watches and does nothing else, and a page that AI only
    /// reads stays behind the chat.
    func follow(_ chat: String, to tab: TabID, for step: AIPageView.Step) {
        guard let hands, hands.works[chat]?.isWatched == true else { return }
        // With several pages at once the view stays where the person is. The small icons lead to the others.
        if hands.takesOneOfSeveral(tab, of: chat) { return }
        guard let shell = host.shell(of: tab) else { return }
        guard hands.works[chat]?.view.comes(for: step, isOnTaskPage: isOnPage(of: chat, in: shell)) == true else { return }
        hands.change(chat) { $0.view.didCome() }
        if tab == shell.store.tabs.activeID { return shell.showPageForAI(in: tab) }
        if shell.allowsSwitch { go(to: tab) } else { shell.store.models[tab]?.isPageWaiting = true }
    }

    /// A page of this task is in view now, not its chat.
    private func isOnPage(of chat: String, in shell: ShellModel) -> Bool {
        guard shell.view == .page, let tab = shell.store.tabs.activeID, let work = hands?.works[chat] else { return false }
        return tab == work.home || work.opened.contains(tab)
    }

    private func go(to tab: TabID) {
        guard let shell = host.shell(of: tab) else { return }
        isFollowing = true
        defer { isFollowing = false }
        shell.store.models[tab]?.isPanelOpen = true
        if tab != shell.store.tabs.activeID { shell.store.select(tab, from: .pointer) }
        if shell.view == .chat, shell.store.models[tab]?.page != nil { shell.showPageForAI(in: tab) }
    }

    /// Another tab came into view.
    func viewChanged(in shell: ShellModel) {
        if shell.view == .chat || shell.isAssistantOpen { sawResult(in: shell) }
        guard !isFollowing, let watchedID, let chat = core?.core(watchedID), hands?.shell(for: chat) === shell else { return }
        stopWatching()
    }

    /// The person clicked or typed on a page. AI stops there at once and waits, and the page is theirs.
    func personUsed(_ tab: TabID) {
        guard let core, let hands, let chat = hands.chat(using: tab) else { return }
        hands.signIns.personUsed(host.model(tab)?.page?.url)
        keepTabs([tab], from: .pointer)
        guard hands.takesOneOfSeveral(tab, of: chat) else { return core.pause(chat) }
        hands.hold(tab, of: chat, true)
        core.pausePage(tab, of: chat)
        showPlace(of: chat)
    }

    // MARK: Marks and pointer

    /// AI is about to click or type, or to ask whether it may. A run of a routine has nobody who reads along.
    func willAct(_ chat: String) {
        guard let id = core?.app(chat), !isOfRoutine(id), let model = models[id] else { return }
        firstActs.begins(in: model)
    }

    /// Shows on the tabs of this task what AI is doing there.
    func showPlace(of chat: String) {
        guard let core, let id = core.app(chat) else { return }
        let work = hands?.works[chat]
        // A page that is only read stays as it is. Where the chat is, a question shows as well.
        let current = work?.current.flatMap { work?.touched.contains($0) == true ? $0 : nil }
        let question = core.question(of: id), asks = question?.tab.flatMap(TabID.init(text:))
        var next: [TabID: AgentMark] = [:]
        if core.isWorking(chat), let work {
            // What goes on beside the page that is in front.
            for page in work.pages.all where work.touched.contains(page.id) && page.doing != .done {
                next[page.id] = page.doing == .paused ? .paused : .working
            }
        }
        if let question, let asks, askedAt[id] != question.id {
            askedAt[id] = question.id
            Task { [weak self] in await self?.hands?.pointAtQuestion(in: asks, of: chat) }
        }
        if question != nil {
            // The tab may have another chat by now.
            let place = asks.flatMap { work?.touched.contains($0) == true ? $0 : nil } ?? current
            for tab in [place, work?.asked ?? work?.home].compactMap({ $0 }) where tab == place || owners[tab] == id {
                next[tab] = .needsAnswer
            }
        } else if let current, core.isWorking(chat) {
            next[current] = core.isPaused(chat) || work?.paused.contains(current) == true ? .paused : .working
        }
        showPages(of: chat, id, asks: asks)
        setMarks(next, of: id)
    }

    /// The pages of the answer, for the small icons, and the one that the live picture shows.
    private func showPages(of chat: String, _ id: ChatID, asks: TabID?) {
        looking.removeValue(forKey: id)?.cancel()
        guard let core, let hands, core.isWorking(chat), let work = hands.works[chat] else {
            if taskPages[id] != nil { taskPages[id] = nil }
            return setPlace(nil, of: id)
        }
        let now = Date.now
        var pages = work.pages
        if let asks, pages.page(asks) != nil || host.model(asks)?.page != nil { pages.set(asks, .needsAnswer, at: now) }
        let shown = pages.all.filter { host.model($0.id)?.page != nil }
        if taskPages[id] != shown { taskPages[id] = shown }
        var wait: TimeInterval?
        hands.change(chat) { wait = $0.choice.update(shown, at: now) }
        setPlace(hands.works[chat]?.choice.shown ?? work.current, of: id)
        guard let wait else { return }
        looking[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.02))
            if !Task.isCancelled { self?.showPlace(of: chat) }
        }
    }

    /// The person chose which page the live picture shows.
    func keepPicture(on tab: TabID, of id: ChatID) {
        guard let chat = core?.core(id), let hands, hands.works[chat] != nil else { return }
        hands.change(chat) { $0.choice.keep(tab, at: .now) }
        showPlace(of: chat)
    }

    /// "Let AI continue": on one page while others go on, or in the whole task.
    func giveBack(_ tab: TabID, of id: ChatID) {
        guard let core, let hands, let chat = core.core(id) else { return }
        guard hands.works[chat]?.paused.contains(tab) == true, !core.isPaused(chat) else { return core.goOn(id) }
        hands.hold(tab, of: chat, false)
        core.goOnWithPage(tab, of: chat)
        showPlace(of: chat)
    }

    /// Where AI is in this chat, when that is a page of its own.
    func place(of id: ChatID) -> TabID? {
        marks(of: id).first { host.model($0.key)?.page != nil }?.key
    }

    /// Tabs the person kept or looks at are not among them.
    func closableTabs(of chat: ChatModel) -> [TabID] {
        openedTabs(of: chat.id).filter { !host.isActive($0) }
    }

    /// The most important mark in a folded group.
    func mark(in group: TabGroup.ID) -> AgentMark? {
        guard !marks.isEmpty else { return nil }
        return host.shells.flatMap { $0.store.tabs.tabs(in: group) }.compactMap { marks[$0] }.max { $0.weight < $1.weight }
    }

    /// The person looks at the chat now, so there is no news in it.
    func sawResult(in shell: ShellModel) {
        shell.chatID.flatMap { models[$0] }?.setNews(false)
    }

    /// The arrow goes there, and what it means lights up when it has arrived.
    /// - Parameter waits: Nobody sees it at its real size, so AI does not wait for it.
    func aim(at box: CGRect, in tab: TabID, of chat: String, _ deed: PointerDeed, waits: Bool = true) async {
        // Finding the place took a moment, and the task may be over by now.
        guard isWorking(chat) else { return }
        let presence = presence(of: tab)
        point(presence, CGPoint(x: box.midX, y: box.midY), in: tab, of: chat)
        (presence.deed, presence.target) = (deed, waits ? nil : box)
        guard waits else { return }
        let isStill = host.motion.effects == .reduced
        try? await Task.sleep(for: .milliseconds(isStill ? 60 : 260))
        presence.target = box
        if !isStill { try? await Task.sleep(for: .milliseconds(180)) }
    }

    /// What was found lights up on the page, and the arrow rests beside it.
    func point(at box: CGRect, in tab: TabID, of chat: String) {
        guard isWorking(chat) else { return }
        let presence = presence(of: tab)
        point(presence, CGPoint(x: box.minX + min(box.width, 220) + 14, y: box.midY), in: tab, of: chat)
        (presence.deed, presence.target) = (.reading, nil)
    }

    /// It really clicks, and there. That is not always the middle of what it means, where something may lie over it.
    /// - Parameter point: Nil when it has no place for a hand.
    func didPress(at point: CGPoint?, in tab: TabID) {
        guard let presence = presences[tab], presence.pointer != nil else { return }
        if let point { presence.pointer = point }
        presence.clicks += 1
    }

    /// The step is done.
    func didAct(in tab: TabID) { if presences[tab]?.target != nil { presences[tab]?.target = nil } }

    private func point(_ presence: AgentPresence, _ point: CGPoint, in tab: TabID, of chat: String) {
        presence.chat = core?.app(chat)
        presence.document = host.model(tab)?.page?.document
        presence.pointer = point
    }

    // MARK: News

    // Routines tell their own news.
    func didAsk(_ id: ChatID, _ question: CoreQuestion) {
        guard !isOfRoutine(id) else { return }
        News.tell(newsTitle(of: id), say("AI needs an answer"), chat: core?.core(id))
        if !showsItself(id) { tellInWindow(id) { say("\($0): it waits for your answer") } }
    }

    /// - Parameter tellsAlways: The person asked to be told. In front, a line in the window says so.
    func didEnd(_ id: ChatID, _ ending: CoreEnding, tellsAlways: Bool = false) {
        hidePointers(of: id)
        if case .stopped = ending { return }
        if !isLookedAt(id) { withAnimation(host.motion.fade) { models[id]?.setNews(true) } }
        // Another app says itself that it is done, where the person asked it.
        guard !worksAlone(id) else { return }
        News.tell(
            newsTitle(of: id), ending == .done ? say("AI is done") : say("AI stopped before it was done"),
            chat: core?.core(id),
            aloud: ending == .done && isLookedAt(id) ? spokenAnswer(of: id) : nil)
        if tellsAlways || !isOfRoutine(id) && !showsItself(id) {
            tellInWindow(id) { ending == .done ? say("\($0): it is done") : say("\($0): it stopped") }
        }
    }

    /// What was asked in a private window stays out of Notification Center.
    private func newsTitle(of id: ChatID) -> String { host.isPrivate ? say("AI") : models[id]?.title ?? say("AI") }

    /// The AI button of the window in front says it. It only knows the chats of its own profile.
    private func showsItself(_ id: ChatID) -> Bool {
        guard let front = host.windows?.front else { return true }
        return front.profile === host
    }

    private func tellInWindow(_ id: ChatID, _ words: (String) -> String) {
        guard News.isInFront(), !isLookedAt(id) else { return }
        let title = models[id]?.title ?? say("AI")
        host.notify(
            Notice(
                text: words(title.count > 40 ? title.prefix(39) + "…" : title),
                action: (say("Show"), { [weak host] in host?.window()?.openChat(id, from: .pointer) })))
    }

    /// New words are never read out while they arrive. Once the answer is there, its beginning is, and the rest is in
    /// the transcript.
    private func spokenAnswer(of id: ChatID) -> String? {
        guard let text = book[id]?.lastAnswer else { return nil }
        let plain = (try? AttributedString(markdown: text)).map { String($0.characters) } ?? text
        return plain.count > 400 ? say("Answer: \(plain.prefix(400))… The rest is in the chat.") : say("Answer: \(plain)")
    }

    /// What stands below a message that AI has not read yet. Some AI apps take nothing in the middle of an answer.
    func whenRead(_ id: ChatID) -> String {
        switch models[id]?.ai?.kind {
        case .antigravity: say("AI reads this after its answer")
        default: say("AI reads this at its next step")
        }
    }
}
