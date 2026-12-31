import AppKit
import NuaAI
import NuaCore
import SwiftUI

/// Small things are removed at once and come back with Undo. What cannot come back is asked about before.
extension ShellModel {
    // MARK: History

    func deleteFromHistory(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let library = space.library
        offerUndo(of: Task { await library.delete(urls) }) {
            say(urls.count, "Deleted 1 page from the history", "Deleted \(urls.count.grouped()) pages from the history")
        }
    }

    func deleteFromHistory(site: String) {
        let library = space.library
        offerUndo(of: Task { await library.deleteHistory(of: site) }) { say("Deleted \(site) from the history") }
    }

    private func offerUndo(of deleting: Task<Library.Undo, Never>, _ text: () -> String) {
        offerUndo(text(), undo: { Task { await deleting.value() } })
    }

    // MARK: Bookmarks and downloads

    func removeBookmarks(_ ids: Set<Bookmark.ID>) {
        let shelf = space.library.shelf, old = shelf.bookmarks
        guard ids.contains(where: { old[$0] != nil }) else { return }
        shelf.change { $0.remove(ids) }
        offerUndo(ids.count == 1 ? say("Bookmark removed") : say("Bookmarks removed"), undo: { shelf.change { $0 = old } })
    }

    /// Only from the list. The files stay where they are.
    func removeDownloads(_ ids: Set<UUID>) {
        guard let (gone, undo, finish) = space.downloads.take(ids) else { return }
        offerUndo(
            say(gone, "Removed 1 download from the list", "Removed \(gone) downloads from the list"), undo: undo, finish: finish)
    }

    // MARK: Skills, routines and memories

    func removeSkill(_ id: String, named name: String) {
        guard let skills else { return }
        skills.hide(id)
        offerUndo(say("Removed \(name)"), undo: { skills.show(id) }, finish: { skills.remove(id) })
    }

    func removeRoutine(_ info: RoutineInfo, from routines: Routines) {
        let id = info.routine.id
        routines.hide(id)
        offerUndo(
            say("Removed “\(info.routine.plan.title)”"), undo: { routines.show(id, isOn: info.routine.on) },
            finish: { routines.remove(id) })
    }

    func forget(_ text: String, in memory: Memory) {
        let forgetting = Task { await memory.forget(text) }
        offerUndo(
            say("Memory removed"),
            undo: { Task { if let place = await forgetting.value { await memory.putBack(text, at: place) } } })
    }

    // MARK: Command-Z

    /// Right after something was removed the key brings it back, unless it is about words somebody types.
    /// - Returns: False when it is for somebody else.
    func undoByKey(at responder: NSResponder?) -> Bool {
        guard notice?.removal?.isOpen == true else { return false }
        if let text = responder as? NSTextView, text.isEditable, text.undoManager?.canUndo == true { return false }
        if let view = responder as? NSView, let id = pageTab(under: view),
            store.models[id]?.page?.engine.takesText == true
        {
            return false
        }
        return undoRemoval()
    }

    static func isUndo(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.charactersIgnoringModifiers?.lowercased() == "z"
            && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
    }
}
