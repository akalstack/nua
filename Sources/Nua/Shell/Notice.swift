import AppKit
import SelancarCore
import SwiftUI

/// A line at the bottom of the page: what just happened, with a way back.
struct Notice: Identifiable {
    let id = UUID()
    var text: String
    /// One of the same kind changes its words in place instead of coming again.
    var kind: String?
    var length = NoticeTime.Length.usual
    /// More to do about it, in a menu called Adjust.
    var choices: [Choice] = []
    var action: (title: String, run: () -> Void)?
    /// What else can be answered, before the action.
    var other: (title: String, run: () -> Void)?
    /// Then it goes where there is no room for it, and the words stay whole.
    var isOtherElsewhere = false
    /// What was removed, as long as it can come back.
    var removal: Removal?

    struct Choice {
        let title: String
        let run: () -> Void
    }

    var hasAction: Bool { action != nil || other != nil || !choices.isEmpty }
    /// A short line without anything to press is gone before anybody would close it.
    var canBeClosed: Bool { hasAction || length != .usual }
}

/// Something small that the person removed. It is out of sight at once, and gone for good when it can no longer be undone:
/// the line about it is gone, something else was removed, or the window closed.
final class Removal {
    private var end: (undo: () -> Void, finish: () -> Void)?

    init(undo: @escaping () -> Void, finish: @escaping () -> Void) { end = (undo, finish) }

    var isOpen: Bool { end != nil }

    func undo() {
        let end = end
        self.end = nil
        end?.undo()
    }

    func finish() {
        let end = end
        self.end = nil
        end?.finish()
    }
}

/// When the line in view goes.
final class NoticeTimer {
    fileprivate var time: NoticeTime?
    fileprivate var work: Task<Void, Never>?
    /// The person closed it while it was still about something that goes on, so it does not come back for the same thing.
    fileprivate var closedKind: String?
    /// Who holds it now.
    fileprivate var holders: Set<Holder> = []
    enum Holder { case pointer, keyboard }
    /// Tests have a clock of their own.
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    var isVoiceOverOn: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }

    func stop() { work?.cancel() }
}

extension ShellModel {
    // MARK: Telling the person

    func notify(_ next: Notice) {
        let timer = noticeTimer, now = timer.now()
        if next.length != .untilOver {
            timer.closedKind = nil
        } else if let kind = next.kind, timer.closedKind == kind {
            return
        }
        // The next one of its kind changes the words in place. Its card would grow or shrink on the way.
        let isSame = next.kind != nil && notice?.kind == next.kind
        var time = NoticeTime(
            next.length, text: next.text, hasAction: next.hasAction, staysForVoice: timer.isVoiceOverOn(), at: now)
        let isNew = notice?.text != next.text
        if isSame, let old = timer.time { time = old.followed(by: time, words: next.text, areNew: isNew, at: now) }
        let last = notice?.removal
        if !isSame { timer.holders = [] }
        withAnimation(isSame ? nil : motion.morph(.entry)) { notice = next }
        if last !== next.removal { last?.finish() }
        timer.time = time
        if !isSame || isNew { announce(next.text) }
        followNotice()
    }

    /// Nothing is asked before something small is removed. It comes back with the button, or with Command-Z.
    /// - Parameter finish: What makes it final.
    func offerUndo(_ text: String, kind: String? = nil, undo: @escaping () -> Void, finish: @escaping () -> Void = {}) {
        let removal = Removal(undo: undo, finish: finish)
        notify(Notice(text: text, kind: kind, action: (say("Undo"), { removal.undo() }), removal: removal))
    }

    /// What was removed last comes back.
    /// - Returns: False when there is nothing.
    func undoRemoval() -> Bool {
        guard let removal = notice?.removal, removal.isOpen else { return false }
        removal.undo()
        closeNotice()
        return true
    }

    /// The person pressed one of its buttons. What was removed is not final before that ran.
    func answerNotice(_ run: () -> Void) {
        let before = notice?.id
        run()
        if notice?.id == before { closeNotice() }
    }

    /// The person had enough of it. What it is about goes on.
    func closeNoticeByHand() {
        if notice?.length == .untilOver { noticeTimer.closedKind = notice?.kind }
        closeNotice()
    }

    func closeNotice() {
        noticeTimer.work?.cancel()
        (noticeTimer.time, noticeTimer.holders) = (nil, [])
        guard let last = notice else { return }
        withAnimation(motion.morph(.entry)) { notice = nil }
        last.removal?.finish()
    }

    /// What it was about is over.
    func closeNotice(ofKind kind: String) {
        if noticeTimer.closedKind == kind { noticeTimer.closedKind = nil }
        if notice?.kind == kind { closeNotice() }
    }

    /// The time stands still while somebody is about to press something.
    func holdNotice(_ holder: NoticeTimer.Holder, _ isOn: Bool) {
        let timer = noticeTimer
        if isOn { timer.holders.insert(holder) } else { timer.holders.remove(holder) }
        if timer.holders.isEmpty { timer.time?.goOn(at: timer.now()) } else { timer.time?.hold(at: timer.now()) }
        followNotice()
    }

    private func followNotice() {
        let timer = noticeTimer
        timer.work?.cancel()
        guard let end = timer.time?.end else { return }
        timer.work = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end - timer.now())))
            if !Task.isCancelled { self?.closeNotice() }
        }
    }

    func announce(_ text: String) {
        didAnnounce(text)
        AccessibilityNotification.Announcement(text).post()
    }
}
