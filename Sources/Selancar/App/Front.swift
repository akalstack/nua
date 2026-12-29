import AppKit

/// How Selancar comes in front of other apps. Since macOS 14 no app can do that by itself: it asks, and macOS says yes where
/// the person just did something for it. An app that is opened from the Dock, Finder, Spotlight or by a link comes to the
/// front without asking, if it is a usual app from its first moment. So it is one, and only a start that nobody sees is not.
enum Front {
    /// Before there is an `NSApplication`, because Chromium brings its own. Nothing of it is in the Dock then.
    static func startUnseen() {
        var me = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kCurrentProcess))
        TransformProcessType(&me, ProcessApplicationTransformState(kProcessTransformToUIElementApplication))
    }

    /// Only after something the person did: a click on a notification, in the menu bar or on a link. Never for what AI, a
    /// routine or a page does.
    static func come() {
        guard !LaunchOptions.staysBehind, !HandsOff.isOn else { return }
        // Right after it took its place in the Dock, macOS does not know it as a usual app yet, and the question is lost.
        NSApp.activate()
        guard !NSApp.isActive else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            if !NSApp.isActive { NSApp.activate() }
        }
    }
}
