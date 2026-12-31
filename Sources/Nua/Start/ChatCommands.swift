import SelancarCore
import SwiftUI

/// What the menu of a chat asks before it does it. A command asks the same.
struct ChatAsk: Equatable {
    enum What { case name, delete }
    let what: What
    let chat: ChatID
}

/// The commands behind "/". Nothing happens here that a button or a menu does not do too, and only the person gets here:
/// what AI, a page, a skill or pasted text says never becomes one.
extension ShellModel {
    /// The chat that is in view. Behind an empty tab there may be one to go forward to, but that is not meant.
    private var commandChat: ChatModel? { view == .start ? nil : shownChat }

    /// Those that make sense now. The rest is not in the list.
    var chatCommands: [ChatCommand] {
        guard ai.isOn(.chat), chats?.core != nil, input?.editing == nil else { return [] }
        return ChatCommand.allCases.filter(isAvailable)
    }

    func isAvailable(_ command: ChatCommand) -> Bool {
        guard let chats, let core = chats.core else { return false }
        let chat = commandChat
        return switch command {
        case .clear: chat != nil
        case .stop: isAvailable(.stopAnswer)
        case .goOn: chat?.isPaused == true
        case .model: center != nil
        case .mode: center != nil && ai.isOn(.browsing)
        case .tabs: hasPages
        case .copy: chat.flatMap(lastAnswer) != nil
        case .replay: chat.map(canReplay) == true
        case .rename, .delete: chat.map { core.core($0.id) != nil } == true
        case .close: chat.map { !chats.openedTabs(of: $0.id).isEmpty } == true
        case .full: isAvailable(.toggleFullChat)
        case .skills: isAvailable(.showSkills)
        case .settings, .help: true
        }
    }

    /// The person chose it in the list. Its word is gone from the input by then, and what else is typed there stays.
    func run(_ command: ChatCommand) {
        // The answer may have ended while the list was open.
        guard isAvailable(command) else { return }
        let chat = commandChat
        switch command {
        case .clear: startFresh()
        case .stop: perform(.stopAnswer, from: .keyboard)
        case .goOn: if let chat { chats?.core?.goOn(chat.id) }
        case .model: open(.providers)
        case .mode: open(.permission)
        case .tabs: open(.tabs)
        case .copy:
            if let answer = chat.flatMap(lastAnswer), Clipboard.take(answer) { notify(Notice(text: say("Copied"))) }
        case .replay: if let chat { replay(chat) }
        case .rename: if let chat { asks = ChatAsk(what: .name, chat: chat.id) }
        case .delete: if let chat { askToDelete(chat) }
        case .close: if let chat, let chats { closeTabs(chats.openedTabs(of: chat.id), from: .keyboard, endsTasks: true) }
        case .full: perform(.toggleFullChat, from: .keyboard)
        case .skills: perform(.showSkills, from: .keyboard)
        case .settings: openSettings(.ai)
        case .help: openSettings(.shortcuts)
        }
    }

    /// At once, with Undo. While AI works on it, it asks first.
    func askToDelete(_ chat: ChatModel) {
        if chat.isRunning { asks = ChatAsk(what: .delete, chat: chat.id) } else { deleteChat(chat.id) }
    }

    private func open(_ kind: PickerModel.Kind) {
        picker.justClosed = nil
        togglePicker(kind)
    }

    private func lastAnswer(of chat: ChatModel) -> String? {
        ChatTurn.turns(of: chat.entries).dropLast(chat.isRunning ? 1 : 0).lazy.reversed().compactMap(\.answer).first
    }

    /// New Chat, but a chat that fills its tab leaves that tab instead of getting another one beside it.
    private func startFresh() {
        let input = input
        if view == .chat, let tab, tab.place.isFromChat, tab.page == nil {
            chats?.release(tab.id)
            withAnimation(motion.morph(.slide)) { tab.place.removeChat() }
            stage?.arrange(motion.panelSpring())
            beginToAsk()
        } else {
            newChat()
        }
        // The tabs were for the old one.
        input?.sharedTabs = []
    }
}
