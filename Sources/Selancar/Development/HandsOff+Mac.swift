import AVFoundation
import AppKit
import LocalAuthentication
import UserNotifications

/// What else of a run could reach the person: the Dock, sounds, the clipboard, other apps, questions and notifications.
/// Each is held back at the place in macOS that everything goes through, so it also holds for what Chromium does.
extension HandsOff {
    /// Questions that opened with nobody there to answer. Each was refused at once, because a run would wait for ever.
    private(set) static var unanswered: [String] = []
    /// What would have opened in another app.
    private(set) static var opened: [String] = []

    static func takeUnanswered() -> [String] {
        defer { unanswered = [] }
        return unanswered
    }

    /// For a check that is about a question. Nil refuses it.
    static var answer: (NSAlert) -> NSApplication.ModalResponse? = { _ in nil }

    /// Something does not go here.
    static func beep() { if !isOn { NSSound.beep() } }

    /// - Parameter block: As `@convention(block)`, with the object first.
    private nonisolated static func replace(_ type: AnyClass?, _ name: String, _ block: Any) {
        let selector = Selector(name)
        guard let type, let method = class_getInstanceMethod(type, selector) else { return }
        // For this class and not for the one it has the method from.
        class_replaceMethod(type, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    private nonisolated static func ofClass(_ type: AnyClass) -> AnyClass? { object_getClass(type) }

    // MARK: Windows and the Dock

    /// Menus, pop-ups and panels choose a level of their own after they were made.
    static func keepLevel() {
        guard staysBehind else { return }
        let name = "setLevel:"
        guard let method = class_getInstanceMethod(NSWindow.self, Selector(name)) else { return }
        typealias Set = @convention(c) (NSWindow, Selector, Int) -> Void
        let usual = unsafeBitCast(method_getImplementation(method), to: Set.self)
        let sets: @convention(block) (NSWindow, Int) -> Void = { window, wanted in
            usual(window, Selector(name), min(wanted, level.rawValue))
        }
        replace(NSWindow.self, name, sets)
        // A space of its own would take the whole screen.
        let nothing: @convention(block) (NSWindow, AnyObject?) -> Void = { _, _ in }
        replace(NSWindow.self, "toggleFullScreen:", nothing)
    }

    static func stayOutOfDock() {
        let app: AnyClass = type(of: NSApplication.shared), name = "setActivationPolicy:"
        guard let method = class_getInstanceMethod(app, Selector(name)) else { return }
        typealias Set = @convention(c) (NSApplication, Selector, Int) -> Bool
        let usual = unsafeBitCast(method_getImplementation(method), to: Set.self)
        let usualApp = NSApplication.ActivationPolicy.regular.rawValue, unseen = NSApplication.ActivationPolicy.accessory.rawValue
        let sets: @convention(block) (NSApplication, Int) -> Bool = { app, wanted in
            usual(app, Selector(name), wanted == usualApp ? unseen : wanted)
        }
        replace(app, name, sets)
        let jumps: @convention(block) (NSApplication, UInt) -> Int = { _, _ in 0 }
        replace(app, "requestUserAttention:", jumps)
    }

    // MARK: Sounds and the clipboard

    static func stayQuiet() {
        // A key that nobody wants.
        let nobody: @convention(block) (NSResponder, Selector) -> Void = { _, _ in }
        replace(NSResponder.self, "noResponderFor:", nobody)
        replace(NSWindow.self, "noResponderFor:", nobody)
        playNothing()
    }

    // Whoever plays one may be on any thread, and so may those further down that are `nonisolated`.
    private nonisolated static func playNothing() {
        let plays: @convention(block) (NSSound) -> Bool = { _ in true }
        replace(NSSound.self, "play", plays)
        let speaks: @convention(block) (AVSpeechSynthesizer, AVSpeechUtterance) -> Void = { _, _ in }
        replace(AVSpeechSynthesizer.self, "speakUtterance:", speaks)
    }

    /// What the person copied stays. Everything that asks for the clipboard gets one of this run.
    nonisolated static func keepClipboard() {
        let name = NSPasteboard.Name("nua-hands-off-\(getpid())")
        let mine = NSPasteboard(name: name)
        let general: @convention(block) (AnyObject) -> NSPasteboard = { _ in mine }
        let selector = Selector(("pasteboardWithName:"))
        guard let method = class_getClassMethod(NSPasteboard.self, selector) else { return }
        typealias Named = @convention(c) (AnyObject, Selector, NSString) -> NSPasteboard
        let usual = unsafeBitCast(method_getImplementation(method), to: Named.self)
        let named: @convention(block) (AnyObject, NSString) -> NSPasteboard = { type, asked in
            asked as String == NSPasteboard.Name.general.rawValue ? mine : usual(type, selector, asked)
        }
        replace(ofClass(NSPasteboard.self), "generalPasteboard", general)
        replace(ofClass(NSPasteboard.self), "pasteboardWithName:", named)
    }

    // MARK: Other apps

    nonisolated static func openNothing() {
        let mac: AnyClass = NSWorkspace.self
        let opens: @convention(block) (NSWorkspace, NSURL) -> Bool = { _, url in
            note(url)
            return true
        }
        replace(mac, "openURL:", opens)
        typealias Opened = @convention(block) (NSRunningApplication?, NSError?) -> Void
        let opensWith: @convention(block) (NSWorkspace, NSURL, AnyObject?, Opened?) -> Void = { _, url, _, done in
            note(url)
            done?(nil, refusal)
        }
        replace(mac, "openURL:configuration:completionHandler:", opensWith)
        replace(mac, "openApplicationAtURL:configuration:completionHandler:", opensWith)
        let opensIn: @convention(block) (NSWorkspace, NSArray, NSURL, AnyObject?, Opened?) -> Void = { _, urls, _, _, done in
            urls.forEach { note($0 as? NSURL) }
            done?(nil, refusal)
        }
        replace(mac, "openURLs:withApplicationAtURL:configuration:completionHandler:", opensIn)
        let shows: @convention(block) (NSWorkspace, NSArray) -> Void = { _, urls in urls.forEach { note($0 as? NSURL) } }
        replace(mac, "activateFileViewerSelectingURLs:", shows)
        let selects: @convention(block) (NSWorkspace, NSString?, NSString) -> Bool = { _, file, _ in
            note(file.map { NSURL(fileURLWithPath: $0 as String) })
            return true
        }
        replace(mac, "selectFile:inFileViewerRootedAtPath:", selects)
        // macOS asks the person about this one, in a window of its own.
        let becomes: @convention(block) (NSWorkspace, NSURL, NSString, (@convention(block) (NSError?) -> Void)?) -> Void = {
            _, _, _, done in done?(refusal)
        }
        replace(mac, "setDefaultApplicationAtURL:toOpenURLsWithScheme:completionHandler:", becomes)
    }

    private nonisolated static func note(_ url: NSURL?) {
        let words = url?.absoluteString ?? "nothing"
        Task { @MainActor in opened.append(words) }
    }
    private nonisolated static var refusal: NSError { NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError) }

    // MARK: Questions and notifications

    static func askNobody() {
        let alert: @convention(block) (NSAlert) -> Int = { alert in
            if let given = answer(alert) { return given.rawValue }
            unanswered.append(alert.messageText)
            return NSApplication.ModalResponse.abort.rawValue
        }
        replace(NSAlert.self, "runModal", alert)
        typealias Chosen = @convention(block) (Int) -> Void
        let cancel = NSApplication.ModalResponse.cancel.rawValue
        for type in [NSSavePanel.self, NSOpenPanel.self] {
            let runs: @convention(block) (NSSavePanel) -> Int = { panel in
                unanswered.append("a panel for files: \(panel.message ?? "")")
                return cancel
            }
            replace(type, "runModal", runs)
            let sheet: @convention(block) (NSSavePanel, NSWindow, Chosen?) -> Void = { panel, _, done in
                unanswered.append("a panel for files: \(panel.message ?? "")")
                done?(cancel)
            }
            replace(type, "beginSheetModalForWindow:completionHandler:", sheet)
            let begins: @convention(block) (NSSavePanel, Chosen?) -> Void = { panel, done in
                unanswered.append("a panel for files: \(panel.message ?? "")")
                done?(cancel)
            }
            replace(type, "beginWithCompletionHandler:", begins)
        }
        // Chromium asks for a printer with these too.
        let prints: @convention(block) (NSPrintPanel, NSPrintInfo) -> Int = { _, _ in
            unanswered.append("a panel for printing")
            return cancel
        }
        replace(NSPrintPanel.self, "runModalWithPrintInfo:", prints)
        typealias Printed = @convention(block) (Int) -> Void
        let printsOn: @convention(block) (NSPrintPanel, NSPrintInfo, NSWindow, Printed?) -> Void = { _, _, _, done in
            unanswered.append("a panel for printing")
            done?(cancel)
        }
        replace(NSPrintPanel.self, "beginSheetUsingPrintInfo:onWindow:completionHandler:", printsOn)
        // The older way tells an object how it went, with a selector.
        typealias Told = @convention(c) (NSObject, Selector, NSPrintPanel, Int, UnsafeMutableRawPointer?) -> Void
        let printsOld:
            @convention(block) (NSPrintPanel, NSPrintInfo, NSWindow, NSObject?, Selector?, UnsafeMutableRawPointer?) -> Void = {
                panel, _, _, asker, selector, context in
                unanswered.append("a panel for printing")
                guard let asker, let selector, let way = asker.method(for: selector) else { return }
                unsafeBitCast(way, to: Told.self)(asker, selector, panel, cancel, context)
            }
        replace(NSPrintPanel.self, "beginSheetWithPrintInfo:modalForWindow:delegate:didEndSelector:contextInfo:", printsOld)
    }

    nonisolated static func tellNobody() {
        // Touch ID or the password of the Mac.
        typealias Proven = @convention(block) (Bool, NSError?) -> Void
        let proves: @convention(block) (LAContext, Int, NSString, Proven?) -> Void = { _, _, _, done in
            done?(false, NSError(domain: LAErrorDomain, code: LAError.userCancel.rawValue))
        }
        replace(LAContext.self, "evaluatePolicy:localizedReason:reply:", proves)
        typealias Allowed = @convention(block) (Bool, NSError?) -> Void
        let asks: @convention(block) (UNUserNotificationCenter, UInt, Allowed?) -> Void = { _, _, done in done?(false, nil) }
        replace(UNUserNotificationCenter.self, "requestAuthorizationWithOptions:completionHandler:", asks)
        typealias Added = @convention(block) (NSError?) -> Void
        let adds: @convention(block) (UNUserNotificationCenter, UNNotificationRequest, Added?) -> Void = { _, _, done in
            done?(nil)
        }
        replace(UNUserNotificationCenter.self, "addNotificationRequest:withCompletionHandler:", adds)
    }

    // MARK: A crash

    /// macOS shows "quit unexpectedly" for an app that dies of a signal. One of a check says where it was and ends by itself.
    /// The runner takes that for the failure it is.
    nonisolated static func dieQuietly() {
        for kind in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS, SIGFPE] {
            signal(kind) { kind in
                var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 60)
                let count = backtrace(&frames, 60)
                backtrace_symbols_fd(&frames, count, STDERR_FILENO)
                _exit(128 + kind)
            }
        }
    }
}
