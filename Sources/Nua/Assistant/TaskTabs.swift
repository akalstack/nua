import SelancarCore
import SwiftUI

/// From a chat in the panel to the list. A dot says that another task has something to tell.
struct AllTasksButton: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let others = AssistantSign(chats.tasks.filter { $0.id != shell.chatID })
        let calls = if case .needsAnswer = others { true } else { others == .news }
        IconButton(symbol: "list.bullet", label: calls ? say("All tasks. Another one has news") : say("All tasks")) {
            shell.openList(from: .pointer)
        }
        .overlay(alignment: .topTrailing) {
            // On the corner of the symbol, as on the letter of the profile.
            Circle().fill(Theme.accent).frame(width: 7, height: 7)
                .padding(.top, 5.5).padding(.trailing, 5).opacity(calls ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The tabs AI opened for a task, in one line of its chat. They are not in the list of tabs, which is the person's own.
struct TaskTabs: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    static let fold = "tabs"
    private static let rowHeight: CGFloat = 32

    var body: some View {
        let _ = WorkCount.built("TaskTabs")
        let tabs = chats.openedTabs(of: chat.id), closed = chats.closedPages(of: chat.id)
        if !tabs.isEmpty || !closed.isEmpty {
            // The row of AI's work lies over the line then, and has its arrow and the way back. The line keeps its room, so what
            // is read does not move when the work ends, and the list opens below that row.
            let isCovered = shell.workRow?.id == chat.id
            let isOpen = chat.folds.isOpen(Self.fold)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    line(tabs, closed, isOpen: isOpen).fixedSize().layoutPriority(1)
                    if !closed.isEmpty {
                        Button {
                            shell.reopenClosedPages(of: chat.id, from: .pointer)
                        } label: {
                            Text(say("Reopen")).words(12, .medium).foregroundStyle(Theme.accent)
                                .padding(.horizontal, 8).frame(height: 26).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(scale: 0.97))
                        .accessibilityLabel(
                            say(closed.count, "Reopen the tab AI opened", "Reopen \(closed.count) tabs AI opened"))
                    }
                    Spacer(minLength: 0)
                    if shell.view == .page, let page = shell.ownPage { WayBack(shell: shell, page: page) }
                }
                .opacity(isCovered ? 0 : 1).allowsHitTesting(!isCovered).accessibilityHidden(isCovered).disabled(isCovered)
                .frame(height: isCovered && isOpen ? ShellLayout.workRowHeight : nil, alignment: .top)
                if isOpen {
                    FadingScroll {
                        VStack(spacing: 1) {
                            ForEach(tabs, id: \.self) { TaskTabRow(shell: shell, chats: chats, id: $0) }
                            ForEach(closed) { ClosedTabRow(shell: shell, chat: chat.id, page: $0) }
                        }
                    }
                    .frame(height: min(CGFloat(tabs.count + closed.count), 5.5) * (Self.rowHeight + 1))
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 4)
            .frame(maxWidth: shell.view == .page ? .infinity : TranscriptView.columnWidth + 32)
            // The text leaves room for the row by itself, so below the open list it would be there twice.
            .padding(.bottom, isCovered && isOpen ? -ShellLayout.workRowHeight : 0)
            .animation(motion.morph(.entry), value: isOpen)
        }
    }

    private func words(_ tabs: Int, closed: Int) -> String {
        if tabs == 0 { return say(closed, "Closed the tab AI opened", "Closed \(closed) tabs AI opened") }
        let open = say(tabs, "1 tab", "\(tabs) tabs")
        return closed == 0 ? open : say("\(open), \(closed) closed")
    }

    private func line(_ tabs: [TabID], _ closed: [ClosedPages.Page], isOpen: Bool) -> some View {
        Button {
            chat.folds.toggle(Self.fold)
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: -4) {
                    ForEach(tabs.prefix(3), id: \.self) { id in
                        SiteIcon(site: shell.profile.tab(id)?.url?.siteName ?? "", size: 15, store: shell.store)
                    }
                }
                Text(words(tabs.count, closed: closed.count)).words(12, .medium)
                    .foregroundStyle(Theme.quiet)
                Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(Rounded(Theme.buttonRadius).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .pointed { isHovering = $0 }
        .accessibilityLabel(
            closed.isEmpty
                ? say(tabs.count, "1 tab of this task", "\(tabs.count) tabs of this task")
                : words(tabs.count, closed: closed.count)
        )
        .accessibilityValue(isOpen ? say("Open") : say("Closed"))
    }
}

/// From AI's page to the one the person came from. It says which one that is.
struct WayBack: View {
    let shell: ShellModel
    let page: BrowserTab
    /// Only as wide as this, beside other words.
    var most: CGFloat?

    /// Written by the page, so without signs that turn text around.
    private var name: String {
        let site = page.url?.siteName ?? ""
        return AddressTitle.shown(page.displayTitle, beside: site) ?? site
    }

    var body: some View {
        Button {
            shell.showOwnPage(from: .pointer)
        } label: {
            HStack(spacing: 6) {
                TabIcon(shell: shell, id: page.id, name: name, size: 15)
                Text(say("Back to \(name)")).words(12, .medium).foregroundStyle(Theme.accent).lineLimit(1)
            }
            .padding(.horizontal, 8).frame(maxWidth: most, alignment: .trailing).frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .help(say("The task goes on beside it"))
    }
}

/// A tab that is closed. A click opens its page again, in the same task.
private struct ClosedTabRow: View {
    let shell: ShellModel
    let chat: ChatID
    let page: ClosedPages.Page
    @State private var isHovering = false

    /// Written by the page, so without signs that turn text around.
    private var name: String { AddressTitle.shown(page.displayTitle, beside: page.url.siteName) ?? page.url.siteName }

    var body: some View {
        Button {
            shell.reopen(page, of: chat, from: .pointer)
        } label: {
            HStack(spacing: 8) {
                SiteIcon(site: page.url.siteName, size: 16, store: shell.store).opacity(0.6)
                Text(name).words(13).foregroundStyle(Theme.quiet).lineLimit(1).layoutPriority(1)
                if name != page.url.siteName {
                    Text(page.url.siteName).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(Rounded(Theme.buttonRadius).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 1))
        .pointed { isHovering = $0 }
        .help(page.url.absoluteString)
        .accessibilityLabel(say("\(name), closed"))
        .accessibilityHint(say("Opens the page again"))
    }
}

private struct TaskTabRow: View {
    let shell: ShellModel
    let chats: ChatController
    let id: TabID
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false
    /// Where a drag began that Escape ended.
    @State private var cancelled: CGPoint?
    @State private var isHeld = false

    var body: some View {
        if let tab = shell.profile.tab(id) {
            HStack(spacing: 8) {
                Button {
                    shell.showPage(ofTask: id, from: .pointer)
                } label: {
                    HStack(spacing: 8) {
                        SiteIcon(site: tab.url?.siteName ?? "", size: 16, store: shell.store)
                        Text(tab.displayTitle).words(13).foregroundStyle(Theme.ink).fadesOut()
                        if let mark = chats.marks[id] { AgentMarkView(mark: mark, size: 13) }
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 1))
                .accessibilityLabel(tab.displayTitle)
                .accessibilityHint(say("Shows the page"))
                .accessibilityActions { menu }
                if isMuted {
                    RowButton(
                        symbol: "speaker.slash.fill", label: say("Muted. Turn on the sound"), reach: .around(2)
                    ) { setMuted(false) }
                }
                // Like on a tab, they take room only while the pointer is here. VoiceOver has them as actions.
                if isHovering {
                    HStack(spacing: 0) {
                        RowButton(symbol: "plus.square.on.square", label: say("Keep as tab"), reach: .around(2)) {
                            keepTab()
                        }
                        RowButton(symbol: "xmark", label: say("Close tab"), reach: .around(2)) { close() }
                    }
                    .transition(.opacity)
                }
            }
            .animation(motion.effects == .reduced ? nil : .easeOut(duration: 0.1), value: isHovering)
            .padding(.leading, 8).padding(.trailing, 4).frame(height: 32)
            .background(
                Rounded(Theme.buttonRadius)
                    .fill(id == shell.store.activeID ? Theme.selected : isHovering ? Theme.hover : .clear)
            )
            .opacity(isHeld ? 0.4 : 1)
            .pointed { isHovering = $0 }
            .contextMenu { menu }
            .gesture(drag)
        }
    }

    @ViewBuilder private var menu: some View {
        Button(say("Show Page")) { shell.showPage(ofTask: id, from: .pointer) }
        if shell.canOpenBesideMyPage(id) {
            Button(say("Open Beside My Page")) { shell.openBesideMyPage(id, from: .pointer) }
        }
        Button(say("Keep as Tab")) { keepTab() }
        Button(isMuted ? say("Turn On Sound") : say("Mute")) { setMuted(!isMuted) }
        Divider()
        Button(say("Close Tab")) { close() }
    }

    private var isMuted: Bool { shell.profile.shell(of: id)?.store.isMuted(id) == true }
    private func setMuted(_ mutes: Bool) {
        shell.profile.shell(of: id)?.store.setMuted(mutes, id)
        shell.announce(mutes ? say("Muted") : say("Sound is on"))
    }

    private func keepTab() {
        chats.keepTabs([id], from: .pointer)
        shell.announce(say("Kept as a tab"))
    }

    private func close() { shell.profile.shell(of: id)?.closeTabs([id], from: .pointer, endsTasks: true) }

    /// Onto the list of tabs it becomes one of the person's, and over the page it opens beside it.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("chat"))
            .onChanged { value in
                guard cancelled != value.startLocation, let stage = shell.stage as? StageView,
                    shell.store.tabs[id] != nil, let chat = stage.chat
                else { return }
                isHeld = true
                stage.hold(.tabs([id]), lead: id, at: stage.convert(chat.onStage(value.location), to: nil))
                shell.cancelHold = {
                    cancelled = value.startLocation
                    isHeld = false
                    shell.cancelHold = nil
                    stage.letGo(drops: false)
                }
            }
            .onEnded { _ in
                guard isHeld else { return }
                isHeld = false
                shell.stage?.letGo(drops: true)
            }
    }
}
