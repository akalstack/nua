import SelancarCore
import SwiftUI

/// At the bottom of the page: what just happened, with a way back. Tabs on top also offer groups here, because
/// they have no sidebar with room for it.
struct NoticeArea: View {
    let shell: ShellModel
    @FocusState private var hasKeyboard: Bool
    private static let height: CGFloat = 44

    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.notice != nil || shell.shareText != nil || shell.agentBar != nil || showsSuggestion(shell) else {
            return .zero
        }
        // As wide as the card is, so what lies beside it can be clicked, and a long one can be pressed at its end.
        let area = area(in: layout)
        let width = min(shell.notice == nil || shell.noticeWidth == 0 ? 440 : shell.noticeWidth, area.width - 32)
        return CGRect(x: area.midX - width / 2, y: bottom(in: layout, shell) - height, width: width, height: height)
    }

    /// Beside an open chat it belongs to the page.
    private static func area(in layout: ShellLayout) -> CGRect { layout.view == .page ? layout.page : layout.card }

    /// In a chat it lies above the input.
    private static func bottom(in layout: ShellLayout, _ shell: ShellModel) -> CGFloat {
        layout.view == .chat ? layout.input(height: shell.inputHeight).minY - 12 : layout.card.maxY - 16
    }

    private static func showsSuggestion(_ shell: ShellModel) -> Bool {
        shell.notice == nil && shell.shareText == nil && shell.agentBar == nil && shell.look.tabs == .horizontal
            && shell.view == .page
            && shell.store.suggestion != nil
    }

    var body: some View {
        let _ = WorkCount.built("NoticeArea")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            ZStack {
                if let notice = shell.notice {
                    ViewThatFits(in: .horizontal) {
                        card(notice, withOther: true)
                        if notice.isOtherElsewhere { card(notice, withOther: false) }
                    }
                    .id(notice.kind ?? notice.id.uuidString)
                    .transition(.opacity)
                }
            }
            .frame(width: max(0, Self.area(in: layout).width - 32), height: Self.height)
            .background { ofTheTab }
            .position(x: Self.area(in: layout).midX, y: Self.bottom(in: layout, shell) - Self.height / 2)
        }
    }

    private func card(_ notice: Notice, withOther: Bool) -> some View {
        NoticeCard(text: notice.text) {
            if !notice.choices.isEmpty { AdjustMenu(choices: notice.choices) }
            if withOther, let other = notice.other {
                NoticeButton(title: other.title, isMain: false) { shell.answerNotice(other.run) }
            }
            if let action = notice.action {
                NoticeButton(title: action.title, isMain: true) { shell.answerNotice(action.run) }
            }
            if notice.canBeClosed {
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 10) { shell.closeNoticeByHand() }
            }
        }
        .focused($hasKeyboard)
        .onChange(of: hasKeyboard) { shell.holdNotice(.keyboard, hasKeyboard) }
        .pointed { shell.holdNotice(.pointer, $0) }
        .onExitCommand { shell.closeNoticeByHand() }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            shell.noticeWidth = $0
        }
    }

    /// Another tab says something else, or nothing, at once.
    private var ofTheTab: some View {
        ZStack {
            if shell.notice != nil {
            } else if let text = shell.shareText {
                NoticeCard(text: text) {
                    NoticeButton(title: say("Stop"), isMain: true) { shell.space.sharing.current?.stop() }
                }
                .id(text)
                .transition(.opacity)
            } else if let agent = shell.agentBar {
                AIItem(.browsing, "watching", shell.ai) {
                    NoticeCard(text: agent.text) {
                        // Beside its open chat they are there already.
                        if !shell.isAssistantOpen, let id = shell.store.activeID, let chats = shell.chats,
                            let chat = chats.model(of: id), (chats.taskPages[chat.id]?.count ?? 0) > 1
                        {
                            PageIcons(shell: shell, chats: chats, chat: chat.id, current: id, most: 4) {
                                shell.showPage(ofTask: $0, from: .pointer)
                            }
                            .padding(.trailing, 6)
                        }
                        NoticeButton(title: agent.button, isMain: true, action: agent.run)
                    }
                }
                .id(agent.text)
                .transition(.opacity)
            } else if Self.showsSuggestion(shell), let suggestion = shell.store.suggestion {
                NoticeCard(text: SuggestionCard.question(suggestion)) {
                    NoticeButton(title: say("Not Now"), isMain: false) { shell.store.answerSuggestion(false) }
                    NoticeButton(title: say("Group"), isMain: true) { shell.store.answerSuggestion(true) }
                }
                .id(SuggestionCard.question(suggestion))
                .transition(.opacity)
            }
        }
        .transaction(value: shell.store.activeID) { $0.animation = nil }
    }
}

extension View {
    /// Undo in a window of its own or on a sheet, where nobody sees the line below the page.
    func removalNotice(_ shell: ShellModel) -> some View { overlay(alignment: .bottom) { RemovalNotice(shell: shell) } }
}

private struct RemovalNotice: View {
    let shell: ShellModel

    var body: some View {
        ZStack {
            if let notice = shell.notice, notice.removal != nil, let action = notice.action {
                NoticeCard(text: notice.text) {
                    NoticeButton(title: action.title, isMain: true) { shell.answerNotice(action.run) }
                        // The key of this window. In a field somebody typed in, it is about the words there.
                        .background {
                            Button("") {
                                let text = NSApp.keyWindow?.firstResponder as? NSTextView
                                if !shell.undoByKey(at: text) { text?.undoManager?.undo() }
                            }
                            .keyboardShortcut("z", modifiers: .command).opacity(0).accessibilityHidden(true)
                        }
                    IconButton(symbol: "xmark", label: say("Close"), iconSize: 10) { shell.closeNoticeByHand() }
                }
                .pointed { shell.holdNotice(.pointer, $0) }
                .id(notice.id).transition(.opacity)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
    }
}

private struct NoticeCard<Buttons: View>: View {
    let text: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 4) {
            Text(text).words(13).foregroundStyle(Theme.ink).lineLimit(1).padding(.trailing, 10)
            buttons
        }
        .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 44)
        .environment(\.isFloating, true)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
    }
}

/// What to do differently.
private struct AdjustMenu: View {
    let choices: [Notice.Choice]
    @State private var isHovering = false

    var body: some View {
        Menu {
            ForEach(choices, id: \.title) { choice in Button(choice.title, action: choice.run) }
        } label: {
            NoticeWords(title: say("Adjust"), isMain: false, isHovering: isHovering)
        }
        .menuStyle(.button).buttonStyle(PressStyle(scale: 0.96)).menuIndicator(.hidden).fixedSize()
        .pointed { isHovering = $0 }
    }
}

struct NoticeButton: View {
    let title: String
    let isMain: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            NoticeWords(title: title, isMain: isMain, isHovering: isHovering)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .pointed { isHovering = $0 }
    }
}

/// The answer most people want lies on a field of its own, and the others are only words until the pointer is there.
private struct NoticeWords: View {
    let title: String
    let isMain: Bool
    let isHovering: Bool

    var body: some View {
        Text(title).words(12.5, .medium).foregroundStyle(isMain || isHovering ? Theme.ink : Theme.quiet)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, isMain ? 12 : 10).frame(height: 28)
            .background {
                if isMain { QuietField() }
                if isHovering { Rounded(Theme.buttonRadius).fill(Theme.hover) }
            }
            .contentShape(Rectangle())
    }
}

/// Offers a group at the bottom of the sidebar. It never groups anything by itself.
struct SuggestionCard: View {
    let shell: ShellModel
    let suggestion: TabSuggester.Suggestion

    static func question(_ suggestion: TabSuggester.Suggestion) -> String {
        say("Group \(suggestion.tabs.count) tabs as “\(suggestion.name)”?")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.question(suggestion)).words(12.5).foregroundStyle(Theme.ink)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                NoticeButton(title: say("Group"), isMain: true) { shell.store.answerSuggestion(true) }
                NoticeButton(title: say("Not Now"), isMain: false) { shell.store.answerSuggestion(false) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.isOnField, true)
        .background(Rounded(Theme.cardRadius).fill(Theme.field))
        .background(Rounded(Theme.cardRadius).fill(Theme.panel))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Suggestion"))
    }
}
