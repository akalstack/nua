import AppKit
import SelancarCore
import SwiftUI

/// A short message at the bottom of the window. It goes away by itself.
struct Notice: Identifiable {
    let id = UUID()
    var text: String
    /// One of the same kind changes its words in place instead of coming again.
    var kind: String?
    /// In seconds. Usually a little longer when there is something to press.
    var lasts: Double?
    /// More to do about it, in a menu called Adjust.
    var choices: [Choice] = []
    var action: (title: String, run: () -> Void)?
    /// What else can be answered, before the action.
    var other: (title: String, run: () -> Void)?
    /// Then it goes where there is no room for it, and the words stay whole.
    var isOtherElsewhere = false

    struct Choice {
        let title: String
        let run: () -> Void
    }
}

/// What can be done with one tab or with several.
extension ShellModel {
    // MARK: Coming forward

    /// This tab with its page, and this window, wherever the person is: in another tab, window or profile, or in another app.
    func comeForward(with id: TabID) {
        guard store.tabs[id] != nil else { return }
        store.select(id, from: .pointer)
        // A chat can fill the tab.
        if view == .chat { showPage(from: .pointer) }
        windows?.bringForward(self)
    }

    // MARK: Closing

    /// Closing one after the other with the pointer: the next cross comes under it, because no tab on top gets another
    /// width until the pointer leaves the bar. After the last one there is none, so they grow.
    func keepTabWidths(closing id: TabID) {
        guard let arrangement = TabArea.arrangement(for: self) as? HorizontalTabArrangement else { return }
        let outline = store.outline
        keptTabWidth = outline.units.last?.tabs.last == id ? nil : arrangement.share(outline)
    }

    func releaseTabWidths() {
        if keptTabWidth != nil { withAnimation(motion.morph(.neighbors)) { keptTabWidth = nil } }
    }

    func closeTabs(_ ids: [TabID], from origin: ActionOrigin) {
        let closed = ids.count { store.tabs[$0].map { !$0.isClosed } ?? false }
        store.close(ids, from: origin)
        guard ids.count > 1, closed > 1 else { return }
        notify(
            Notice(
                text: say("Closed \(closed) tabs"), action: (say("Undo"), { [weak self] in self?.store.reopen(from: .pointer) })))
    }

    /// The tabs around the one in view. Pinned tabs stay, as they do in other browsers.
    var otherTabs: [TabID] {
        let kept = store.selection.ids.union(store.tabs.split(of: store.tabs.activeID)?.panes ?? [])
        return store.tabs.regular.filter { $0.id != store.tabs.activeID && !kept.contains($0.id) && !$0.isEarlier }.map(\.id)
    }

    // MARK: Clear

    /// Somebody still needs it: it plays, records or loads a file, AI works on it, or words for AI wait in it.
    private func isNeeded(_ id: TabID) -> Bool {
        store.isInUse(id) || store.needsPage(id) || chats?.marks[id] != nil || isShared(id)
            || store.models[id]?.input.text.trimmed.isEmpty == false
    }

    /// What **Clear** would close, before the pages are asked whether they hold words that were not sent.
    var clearableTabs: [TabID] {
        let all = store.tabs.clearable()
        return all.isEmpty ? [] : store.tabs.clearable(keeping: Set(all.filter(isNeeded)))
    }

    /// Closes the tabs nobody uses now. Nothing is asked before, because one Undo brings all of them back.
    func clearTabs(from origin: ActionOrigin) async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        let busy = await store.busy(among: clearableTabs)
        // The person may have gone to another tab meanwhile, or AI may have begun.
        let ids = store.tabs.clearable(keeping: busy.union(store.tabs.clearable().filter(isNeeded)))
        guard !ids.isEmpty else { return notify(Notice(text: say("These tabs are still in use, so they stay open"))) }
        let count = ids.count, left = store.tabs.clearable().count - count
        // A new tab that was never used has nothing to bring back.
        let comesBack = ids.contains { store.models[$0]?.page != nil || store.tabs[$0]?.url != nil }
        store.close(ids, from: origin)
        var text = say(count, "Closed 1 tab", "Closed \(count) tabs")
        if left > 0 { text += ". " + say(left, "1 is still in use", "\(left) are still in use") }
        notify(
            Notice(
                text: text, lasts: 10,
                action: comesBack
                    ? (
                        say("Undo"),
                        { [weak self] in
                            guard let self else { return }
                            _ = store.reopen(Set(ids))
                            closeNotice()
                        }
                    ) : nil))
    }

    /// Folds the list in the sidebar to the tab in view, or shows all of it again.
    func foldTabs(from origin: ActionOrigin) {
        let isFolded = !store.tabs.isListFolded
        store.setListFolded(isFolded, from: origin)
        if !isFolded { list.reveal { [weak self] in self?.placeOfActiveTab } }
        announce(isFolded ? say("Tabs, folded") : say("Tabs, open"))
    }

    private var placeOfActiveTab: CGRect? {
        let outline = store.outline
        return store.activeID.flatMap(outline.row(of:)).flatMap { TabArea.arrangement(for: self).frames(outline).rows[$0] }
    }

    /// Before something in the list is typed or pointed at.
    func unfoldTabs() { if store.isListFolded { store.setListFolded(false, from: .keyboard) } }

    // MARK: What commands are about

    /// The tabs selected together, or else the item in view.
    var chosenTabs: [TabID] {
        if !store.selection.isEmpty { return store.inOrder(store.selection.ids) }
        return store.tabs.activeID.map { store.targets(for: $0) } ?? []
    }

    var chosenGroup: TabGroup.ID? {
        if case .group(let id) = store.selection.cursor { return id }
        return chosenTabs.first.flatMap { store.tabs[$0]?.groupID }
    }

    // MARK: Groups

    /// Its name is typed right away. Without a name it is just a group.
    func group(_ ids: [TabID], from origin: ActionOrigin) {
        unfoldTabs()
        store.arrange(from: origin) { store.renamedGroup = $0.group(ids) }
        store.selection.clear()
        if origin == .keyboard { showSidebarForKeyboard() }
    }

    func closeGroup(_ id: TabGroup.ID, from origin: ActionOrigin) { closeTabs(store.tabs.tabs(in: id), from: origin) }

    func toggleFold(_ id: TabGroup.ID, from origin: ActionOrigin) {
        guard let group = store.tabs[group: id] else { return }
        store.markFolding(id)
        store.arrange(from: origin) { $0.setFolded(!group.isFolded, id) }
        announce(group.isFolded ? say("\(group.displayName) opened") : say("\(group.displayName) folded"))
    }

    /// - Parameter name: Nil keeps the old one.
    func finishRenaming(_ name: String?) {
        guard let id = store.renamedGroup else { return }
        store.renamedGroup = nil
        if let name { store.arrange { $0.rename(id, name.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        stage?.settlePeek()
        focusForView()
    }

    // MARK: Pinned tabs

    /// A pinned tab whose page went on from its address.
    func pinThatLeft(_ id: TabID?) -> BrowserTab? {
        guard let id, let tab = store.tabs[id], tab.isPinned, tab.hasLeftHome, tab.url?.isOwnPage != true else { return nil }
        return tab
    }

    func goBackToPin(_ id: TabID) {
        guard let home = pinThatLeft(id)?.home else { return }
        store.load(home, in: id)
    }

    /// The tile leads to the page it shows now.
    func pinThisPage(_ id: TabID) {
        guard let tab = pinThatLeft(id), let old = tab.home, let new = tab.url else { return }
        store.arrange { $0.setHome(new, id) }
        notify(
            Notice(
                text: say("The pinned tab now opens \(tab.displayTitle)"),
                action: (say("Undo"), { [weak self] in self?.store.arrange { $0.setHome(old, id) } })))
    }

    /// Closing keeps the tile. This takes it away, also when it is closed.
    func removePins(_ ids: [TabID], from origin: ActionOrigin) {
        let pins = ids.filter { store.tabs[$0]?.isPinned == true }
        guard let first = pins.first.flatMap({ store.tabs[$0] }) else { return }
        store.close(pins, from: origin, removesPins: true)
        let count = pins.count
        notify(
            Notice(
                text: count == 1 ? say("Removed \(first.pinnedName)") : say("Removed \(count) pinned tabs"), lasts: 10,
                action: (
                    say("Undo"),
                    { [weak self] in
                        guard let self else { return }
                        _ = store.reopen(Set(pins))
                        closeNotice()
                    }
                )))
    }

    func copyAddress(of id: TabID) {
        guard let url = store.models[id]?.page?.url ?? store.tabs[id]?.url else { return }
        if Clipboard.take(url.absoluteString) { notify(Notice(text: say("Copied"))) }
    }

    // MARK: AI

    /// The tabs lie in the input, and the question is still to be typed.
    func askAbout(_ ids: [TabID]) {
        guard chats != nil else { return }
        if view == .page, !isAssistantOpen { showPagePanel(from: .pointer) }
        for id in ids where !isShared(id) { toggleShared(id) }
        stage?.focusInput(selectingAll: false)
    }

    // MARK: Keyboard in the list

    func focusTabs() {
        showSidebarForKeyboard()
        stage?.focusTabs()
        store.showsCursor = true
    }

    func showSidebarForKeyboard() {
        if look.tabs == .vertical, look.hidesSidebar { setPeeking(true, from: .keyboard) }
    }

    /// Return on the row of the arrow keys.
    func openCursor() {
        switch store.selection.cursor {
        case .unit(let id):
            if store.selection.ids.count > 1 { return }
            if id == store.tabs.activeID { focusForView() } else { store.select(id, from: .keyboard) }
        case .group(let id): toggleFold(id, from: .keyboard)
        case .heading: foldTabs(from: .keyboard)
        case .newTab: perform(.newTab, from: .keyboard)
        case .earlier: store.toggleEarlier(from: .keyboard)
        case nil: break
        }
    }

    // MARK: Telling

    func notify(_ next: Notice) {
        // The next one of its kind changes the words in place. Its card would grow or shrink on the way.
        let isSame = next.kind != nil && notice?.kind == next.kind
        withAnimation(isSame ? nil : motion.morph(.entry)) { notice = next }
        notices += 1
        let number = notices
        announce(next.text)
        Task { [weak self] in
            let time = next.lasts ?? (next.action == nil ? 4 : 7)
            guard time < .infinity else { return }
            try? await Task.sleep(for: .seconds(time))
            guard let self, notices == number else { return }
            closeNotice()
        }
    }

    func closeNotice() { withAnimation(motion.morph(.entry)) { notice = nil } }

    func announce(_ text: String) {
        didAnnounce(text)
        AccessibilityNotification.Announcement(text).post()
    }
}
