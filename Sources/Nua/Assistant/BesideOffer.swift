import SelancarCore
import SwiftUI

/// Two pages that belong together, offered below an answer. Nothing moves before the click.
struct BesideOffer: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let pair: PagePair
    @State private var isHovering = false
    /// It never comes up while the person types, and stays once it is there.
    @State private var hasCome = false

    private var isTyping: Bool { shell.input?.text.trimmed.isEmpty == false }

    var body: some View {
        if !chat.isRunning, hasCome || !isTyping, shell.canOpenSideBySide(pair) {
            let names = [pair.left, pair.right].map(shell.name(of:))
            Button {
                shell.openSideBySide(pair, of: chat.id, from: .pointer)
            } label: {
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        ForEach([pair.left, pair.right]) { SiteIcon(site: $0.url.siteName, size: 16, store: shell.store) }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(say("Open Side by Side")).words(13, .medium).foregroundStyle(Theme.ink)
                        Text(verbatim: names.joined(separator: " · ")).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Rounded(Theme.buttonRadius).fill(isHovering ? Theme.hover : Theme.field))
                .overlay {
                    if DisplayNeeds.shared.increasesContrast { Rounded(Theme.buttonRadius).strokeBorder(Theme.strongEdge) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .pointed { isHovering = $0 }
            .help(say("Both pages lie next to each other, and one step takes it back"))
            .accessibilityLabel(say("Open side by side: \(names[0]) and \(names[1])"))
            .onAppear { hasCome = true }
        }
    }
}

extension ShellModel {
    /// The tab of an offered page: the same one, or another of this window that has the page by now.
    private func tab(for page: ClosedPages.Page) -> TabID? {
        store.tabs[page.id] != nil ? page.id : store.tabs.ofTasks.first { $0.url == page.url }?.id
    }

    /// As the browser names it now, without signs that turn text around.
    func name(of page: ClosedPages.Page) -> String {
        let tab = tab(for: page).flatMap { store.tabs[$0] }
        let site = (tab?.url ?? page.url).siteName
        return AddressTitle.shown(tab?.displayTitle ?? page.displayTitle, beside: site) ?? site
    }

    /// Not when both are next to each other already, or have no room, also without the chat.
    func canOpenSideBySide(_ pair: PagePair) -> Bool {
        guard !isLinkWindow, chats != nil else { return false }
        // It is in another window, and pages do not change windows for this.
        let elsewhere = [pair.left, pair.right].contains { store.tabs[$0.id] == nil && profile.tab($0.id) != nil }
        guard !elsewhere, fitsBeside(SplitLayout([TabID(), TabID()])) else { return false }
        guard let left = tab(for: pair.left), let right = tab(for: pair.right) else { return true }
        return left != right && store.tabs.split(of: left)?.open.contains(right) != true
    }

    /// The person clicked the offer. AI's pages stay with their task, and count as in view meanwhile.
    func openSideBySide(_ pair: PagePair, of chat: ChatID, from origin: ActionOrigin) {
        guard canOpenSideBySide(pair) else { return }
        let before = store.tabs, viewBefore = view
        let ids = [pair.left, pair.right].compactMap { page -> TabID? in
            if let open = tab(for: page) { return open }
            chats?.forgetClosed(page.id, of: chat)
            return openBehind(page.url, of: chat, from: .keyboard)
        }
        guard ids.count == 2 else { return }
        var isDone = false
        store.arrange(from: .keyboard) { isDone = $0.openSideBySide(ids) }
        guard isDone else { return }
        let after = store.tabs
        // The pages have their new size at once.
        showPage(ofTask: ids.first { $0 == before.activeID } ?? ids[0], from: .keyboard)
        foldChatForGuest(from: .keyboard)
        stage?.arrange(nil)
        notify(
            Notice(
                text: say("\(ids.count) pages side by side"),
                action: (
                    say("Undo"),
                    { [weak self] in
                        guard let self else { return }
                        store.arrange(from: .keyboard) { tabs in
                            // Two pages of a task lie beside the list, and it did not change.
                            if tabs.isArranged(like: after) { tabs.goBack(to: before) }
                            if tabs.split(of: ids[0])?.contains(ids[1]) == true { tabs.takeOut(ids[1]) }
                        }
                        if let old = before.activeID, store.tabs[old] != nil { store.select(old, from: .keyboard) }
                        if viewBefore == .chat, store.activeID == before.activeID { openInFull(from: .keyboard) }
                        stage?.arrange(nil)
                    }
                )))
        announce(say("\(ids.count) pages side by side"))
    }
}
