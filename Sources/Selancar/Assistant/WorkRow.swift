import SelancarCore
import SwiftUI

/// What AI does now, in one row under the name of a chat beside a page. It stands still while the text scrolls below it. Its
/// small picture is `LivePicture`, which lies over its left end.
struct WorkRow: View {
    let shell: ShellModel

    var body: some View {
        let _ = WorkCount.built("WorkRow")
        if let chats = shell.chats, let chat = shell.rowChat.flatMap({ chats.models[$0] }) {
            let pages = chats.taskPages[chat.id] ?? [], tab = shell.pictured ?? chats.places[chat.id]
            HStack(spacing: 10) {
                if shell.workPictureWidth > 0 {
                    Color.clear.frame(width: shell.workPictureWidth, height: 1)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 2) {
                        Text(chat.work.words).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                            .contentTransition(.opacity)
                        // At the end, so it stands still while the words change.
                        Spacer(minLength: 0)
                        tabsArrow(chats, chat)
                    }
                    if let site = tab.map(shell.siteOfPage), !site.isEmpty {
                        Text(site).words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    if pages.count > 1 { others(chats, chat.id, pages, tab) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // There is no picture on AI's own page, so there is room for it.
                if shell.view == .page, let page = shell.ownPage {
                    WayBack(shell: shell, page: page, most: 170).padding(.trailing, -8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(say("What AI does now"))
        }
    }

    /// Opens the list of the task's tabs below this row, as its line does while nothing runs.
    @ViewBuilder private func tabsArrow(_ chats: ChatController, _ chat: ChatModel) -> some View {
        let count = chats.openedTabs(of: chat.id).count, isOpen = chat.folds.isOpen(TaskTabs.fold)
        if count > 0 {
            Button {
                chat.folds.toggle(TaskTabs.fold)
            } label: {
                Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(radius: Theme.smallRadius))
            .padding(.vertical, -2)
            .accessibilityLabel(say(count, "1 tab of this task", "\(count) tabs of this task"))
            .accessibilityValue(isOpen ? say("Open") : say("Closed"))
        }
    }

    private func others(_ chats: ChatController, _ id: ChatID, _ pages: [TaskPage], _ tab: TabID?) -> some View {
        let done = pages.count { $0.doing == .done }
        let words = Text(say("\(done) of \(pages.count) pages done")).words(12).monospacedDigit().foregroundStyle(Theme.quiet)
            .lineLimit(1).fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                PagesOfTask(shell: shell, chats: chats, id: id, current: tab, most: TaskPages.shown, isShort: true)
                words
            }
            HStack(spacing: 8) {
                PagesOfTask(shell: shell, chats: chats, id: id, current: tab, most: 2, isShort: true)
                words
            }
            PagesOfTask(shell: shell, chats: chats, id: id, current: tab, most: 3, isShort: true)
        }
        .frame(height: 28)
        // The icons have room of their own around them.
        .padding(.leading, -6)
    }
}

extension ShellModel {
    /// The chat beside a page whose task has something to show at its top.
    var workRow: ChatModel? {
        guard view == .page, isAssistantOpen, !isListOpen, pictured != nil || chatWithPages != nil else { return nil }
        return shownChat
    }
}
