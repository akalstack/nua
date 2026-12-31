import AppKit
import SelancarCore
import SwiftUI

/// Several tasks chosen at once in the list, as tabs are. No chat opens by it.
extension ShellModel {
    /// The list as it is seen: with a search only what was found.
    var taskBoard: TaskBoard {
        TaskBoard(chats?.tasks ?? [], order: chats?.taskOrder ?? [], query: taskSearch.sought)
    }

    private func taskRows(from open: ChatID? = nil) -> ListSelection<ChatID, ChatID>.Rows {
        .init(taskBoard.items.map(\.id), open: open)
    }

    /// The chosen ones from top to bottom.
    var chosenTasks: [TaskItem] {
        let ids = taskSearch.chosen.ids
        return ids.isEmpty ? [] : taskBoard.items.filter { ids.contains($0.id) }
    }

    /// A click opens the chat, and with Shift or Command it only chooses.
    func pressTask(_ id: ChatID, _ keys: NSEvent.ModifierFlags) {
        guard keys.contains(.shift) || keys.contains(.command) else {
            taskSearch.chosen.clear()
            return openChat(id, from: .pointer)
        }
        if keys.contains(.shift) {
            taskSearch.chosen.extend(to: id, in: taskRows(from: taskSearch.selection))
        } else {
            // The open chat does not join by itself: what is chosen here may be deleted.
            taskSearch.chosen.toggle(id, in: taskRows())
        }
        // From here the arrow keys, Delete and Escape are about the list.
        stage?.focusTaskRows()
        announceChosen()
    }

    func chooseAllTasks() {
        taskSearch.chosen.select(taskBoard.items.map(\.id))
        announceChosen()
    }

    /// The arrow keys with Shift take along what they pass.
    func extendTasks(by step: Int) {
        taskSearch.chosen.moveCursor(by: step, extending: true, in: taskRows(from: taskSearch.selection))
        stage?.focusTaskRows()
        announceChosen()
    }

    /// Without Shift they go on to one task, and that is the end of the selection.
    func moveInTasks(by step: Int) {
        let items = taskBoard.items
        taskSearch.chosen.moveCursor(by: step, extending: false, in: taskRows(from: taskSearch.selection))
        guard let id = taskSearch.chosen.cursor, let item = items.first(where: { $0.id == id }) else { return }
        taskSearch.byKeys = true
        taskSearch.selection = id
        announce("\(item.title), \(item.state.words)")
        browse(to: id)
    }

    /// What is no longer in the list, or not found any more, must not be deleted unseen.
    func keepChosenTasks() {
        guard !taskSearch.chosen.isEmpty else { return }
        taskSearch.chosen.keep(Set(taskBoard.items.map(\.id)), in: taskRows())
    }

    private func announceChosen() { announce(say("\(taskSearch.chosen.ids.count) selected")) }

    // MARK: What is done with them

    /// It comes back with Undo. Only work that would end is asked about, once for all of them.
    func askToDelete(_ items: [TaskItem]) {
        guard !items.isEmpty else { return }
        if items.contains(where: \.state.isRunning) { taskSearch.asked = items.map(\.id) } else { deleteTasks(items.map(\.id)) }
    }

    func deleteTasks(_ ids: [ChatID]) {
        taskSearch.asked = []
        taskSearch.chosen.clear()
        deleteChats(ids)
    }
}

extension TaskListSurface {
    override var acceptsFirstResponder: Bool { !isHidden }
    /// Tab does not stop at it. The keyboard comes with a selection.
    override var canBecomeKeyView: Bool { false }

    override func resignFirstResponder() -> Bool {
        shell.taskSearch.chosen.endKeyboard()
        return super.resignFirstResponder()
    }

    override func selectAll(_ sender: Any?) { shell.chooseAllTasks() }

    override func keyDown(with event: NSEvent) {
        let keys = event.modifierFlags
        func move(_ step: Int) {
            if keys.contains(.option), let id = shell.taskSearch.chosen.cursor { return shell.moveTask(id, by: step) }
            let step = keys.contains(.command) ? step * 100_000 : step
            if keys.contains(.shift) { shell.extendTasks(by: step) } else { shell.moveInTasks(by: step) }
        }
        switch event.specialKey {
        case .upArrow: move(-1)
        case .downArrow: move(1)
        case .home: move(-100_000)
        case .end: move(100_000)
        case .carriageReturn, .enter:
            guard let id = shell.taskSearch.chosen.cursor else { return }
            shell.taskSearch.chosen.clear()
            shell.openChat(id, from: .keyboard)
        case .delete, .deleteForward: shell.askToDelete(shell.chosenTasks)
        case .tab, .backTab: leave()
        default:
            guard event.characters == "\u{1B}" else { return super.keyDown(with: event) }
            if shell.taskSearch.chosen.isEmpty { leave() } else { shell.taskSearch.chosen.clear() }
        }
    }

    /// Back to where one types.
    private func leave() {
        if shell.taskSearch.isOpen { focus() } else { shell.stage?.focusInput(selectingAll: false) }
    }
}
