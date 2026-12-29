import SelancarCore
import SwiftUI

/// The pages of tasks whose tabs are closed, in one file of the profile. A private window keeps them in memory.
@Observable
final class ClosedPageList {
    private(set) var pages = ClosedPages()
    @ObservationIgnored let file: SavedFile<ClosedPages>
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var isLoaded = false

    init(file: URL?) {
        self.file = SavedFile(file)
        loading = Task { [weak self, file = self.file] in
            let saved = await file.load()
            guard let self else { return }
            isLoaded = true
            guard let saved else { return pages == ClosedPages() ? () : file.save(pages) }
            pages.merge(saved)
            if pages != saved { file.save(pages) }
        }
    }

    func change(_ body: (inout ClosedPages) -> Void) {
        var next = pages
        body(&next)
        guard next != pages else { return }
        pages = next
        // Before the file was read, what it holds would be lost.
        if isLoaded { file.save(pages) }
    }

    func keep(only isKnown: (String) -> Bool) async {
        await loading?.value
        change { $0.keep(only: isKnown) }
    }

    func flush() async {
        await loading?.value
        await file.flush()
    }
}

/// Tabs AI opened close by themselves when their task was not used for a while. The chat still lists what they were.
extension ChatController {
    /// A task that has been over for this long lets its pages sleep.
    private static let restsAfter: TimeInterval = 5 * 60

    private var closedList: ClosedPageList? { host.shells.first?.space.closedPages }

    /// The ones that are open again, after Undo, are not among them.
    func closedPages(of chat: ChatID) -> [ClosedPages.Page] {
        guard let list = closedList?.pages.tasks[task(of: chat)] else { return [] }
        return list.filter { host.tab($0.id) == nil }
    }

    /// Right before they close.
    func rememberClosed(_ tabs: [TabID], in store: BrowserStore) {
        for (task, tabs) in Dictionary(grouping: tabs.compactMap { store.tabs[$0] }, by: { $0.task ?? "" }) where !task.isEmpty {
            let pages = tabs.compactMap { tab in
                tab.url.map { ClosedPages.Page(id: tab.id, url: $0, title: tab.title) }
            }
            store.space.closedPages.change { $0.add(pages, of: task) }
        }
    }

    func forgetClosed(_ page: TabID, of chat: ChatID) {
        let task = task(of: chat)
        closedList?.change { $0.remove(page, of: task) }
    }

    func forgetClosed(ofTask task: String) { closedList?.change { $0.remove(task: task) } }
    func forgetClosedOfGoneChats() async {
        await closedList?.keep { [weak self] in self?.chat(ofTask: $0) != nil }
    }

    /// When something last happened in the chat of a task. Nil while it works, waits for the person or is paused, and for what
    /// belongs to no chat, such as a macro.
    private func lastUse(ofTask task: String) -> Date? {
        guard let id = chat(ofTask: task), let model = models[id] else { return nil }
        // Only its pages say when they were used.
        if id == .fromAI { return .distantPast }
        guard !model.isRunning, !model.needsAnswer, !model.isPaused, model.waiting.messages.isEmpty else { return nil }
        let isTyped = host.visible.contains { $0.taskInputs[id]?.text.trimmed.isEmpty == false }
        return isTyped ? nil : model.updatedAt
    }

    private func unusedTabs(for age: TimeInterval, _ now: Date) -> [TabID] {
        TaskTabAge.unused(host.allTabs, for: age, now: now, used: lastUse(ofTask:))
    }

    /// Closes them without a word. What is in view, busy or used for something stays with its task, and is looked at again an
    /// hour later. Pages that sleep are not loaded for it.
    func closeUnused(hours: Int, now: Date = .now) async {
        guard hours > 0, !host.isPrivate, core?.hasLoaded != false else { return }
        let age = Double(hours) * 3600
        for shell in host.shells {
            let store = shell.store
            func mine() -> [TabID] {
                unusedTabs(for: age, now).filter { store.tabs[$0] != nil && !shell.isInView($0) && !shell.isNeeded($0) }
            }
            let asked = mine()
            guard !asked.isEmpty else { continue }
            let busy = await store.busy(among: asked)
            // A moment has passed, and the person or AI may have come back.
            let still = Set(mine())
            let gone = asked.filter { still.contains($0) && !busy.contains($0) }
            guard !gone.isEmpty else { continue }
            rememberClosed(gone, in: store)
            store.close(gone, from: .keyboard, remembers: false)
        }
    }

    /// Soon after a task is over its pages sleep, whatever time the person chose for their own.
    func sleepUnused(in store: BrowserStore, _ saving: MemorySaving, now: Date = .now) async {
        guard saving != .off else { return }
        let ids = unusedTabs(for: Self.restsAfter, now).filter { id in
            store.loaded.contains(id) && !store.space.sites.rules.staysAwake(store.tabs[id]?.url)
        }
        if !ids.isEmpty { await store.sleep(ids) }
    }
}

extension ShellModel {
    /// Also a page of a split view, whether it is active or folded, and one of AI that the person put beside their own.
    func isInView(_ id: TabID) -> Bool {
        id == store.tabs.activeID || store.tabs.split(of: store.tabs.activeID)?.panes.contains(id) == true
            || store.tabs.isGuest(id)
    }

    /// In the task it belonged to, and in view.
    func reopen(_ page: ClosedPages.Page, of task: ChatID, from origin: ActionOrigin) {
        chats?.forgetClosed(page.id, of: task)
        reopen(page.url, of: task, from: origin)
    }

    /// All of them, behind what is in view.
    func reopenClosedPages(of task: ChatID, from origin: ActionOrigin) {
        guard let chats else { return }
        let pages = chats.closedPages(of: task)
        for page in pages {
            chats.forgetClosed(page.id, of: task)
            openBehind(page.url, of: task, from: origin)
        }
        if !pages.isEmpty { announce(say(pages.count, "Opened 1 tab again", "Opened \(pages.count) tabs again")) }
    }

    /// The buttons that close what AI opened. The chat still lists it.
    func closeOpenedTabs(_ tabs: [TabID], from origin: ActionOrigin) {
        for shell in profile.shells {
            let mine = tabs.filter { shell.store.tabs[$0] != nil }
            guard !mine.isEmpty else { continue }
            chats?.rememberClosed(mine, in: shell.store)
            shell.closeTabs(mine, from: origin, endsTasks: true)
        }
    }
}
