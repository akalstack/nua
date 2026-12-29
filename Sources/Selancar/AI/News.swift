import AppKit
import SelancarCore
import SwiftUI
import UserNotifications

/// Notifications of macOS. Never with words of a page, because they also show on a locked screen.
enum News {
    private static var isUsable: Bool { !LaunchOptions.usesScratch && Bundle.main.bundleIdentifier != nil }
    private static let clicks = Clicks()

    /// - Parameters:
    ///   - chat: Opens with a click. The name the core gave it.
    ///   - aloud: What VoiceOver says instead. It never gets into a notification.
    static func tell(_ title: String, _ text: String, chat: String? = nil, aloud: String? = nil) {
        AccessibilityNotification.Announcement(aloud ?? text).post()
        guard !isInFront() else { return }
        send(title, text, chat)
    }

    /// Tests listen here instead.
    static var send: @MainActor (_ title: String, _ text: String, _ chat: String?) -> Void = { title, text, chat in
        guard isUsable else { return }
        Task {
            guard await ask() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = text
            if let chat { content.userInfo = ["chat": chat] }
            // News about the same run takes the place of the last one.
            let request = UNNotificationRequest(identifier: chat ?? UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    /// Whether a line in a window would be seen. Selancar can also be the app in front without any window.
    static var isInFront: @MainActor () -> Bool = {
        LaunchOptions.usesScratch
            || NSApp.isActive && NSApp.windows.contains { $0 is BrowserWindow && $0.occlusionState.contains(.visible) }
    }

    /// macOS asks the person once. After that this only says what they answered.
    @discardableResult
    static func ask() async -> Bool { await mayNotify() == true }

    /// Nil in runs that leave macOS alone. Tests answer by themselves.
    static var mayNotify: @MainActor () async -> Bool? = {
        guard isUsable else { return nil }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }
    /// The person said no to macOS, or turned them off there. Never asks.
    static var isBlocked: @MainActor () async -> Bool = {
        guard isUsable else { return false }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
    static func openSystemSettings() {
        let place = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id="
        URL(string: place + (Bundle.main.bundleIdentifier ?? "")).map { _ = NSWorkspace.shared.open($0) }
    }

    static func listen(_ center: WindowCenter) {
        guard isUsable else { return }
        clicks.center = center
        UNUserNotificationCenter.current().delegate = clicks
    }

    /// macOS tells one object of an app about all of its notifications. This is that one, and passes on what belongs to
    /// websites: the engine shows those and knows what a click means.
    final class Clicks: NSObject, UNUserNotificationCenterDelegate {
        weak var center: WindowCenter?
        private weak var engine: (any UNUserNotificationCenterDelegate)?
        /// Clicks on a website's notification that came before the engine listened, as when a click starts Selancar.
        private var early: [(any UNUserNotificationCenterDelegate) -> Void] = []

        /// Chromium calls this by its name, see mac_notification_service_un.mm.
        @objc(setEngineDelegate:) func setEngineDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {
            engine = delegate
            guard let delegate else { return }
            let all = early
            early = []
            all.forEach { $0(delegate) }
        }

        /// Every one of a website carries its id in there.
        nonisolated static func isOfSite(_ info: [AnyHashable: Any]) -> Bool { info["notificationId"] != nil }

        nonisolated func userNotificationCenter(
            _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
            withCompletionHandler done: @escaping () -> Void
        ) {
            let info = response.notification.request.content.userInfo
            let chat = info["chat"] as? String, isOfSite = Self.isOfSite(info)
            nonisolated(unsafe) let (center, response) = (center, response)
            DispatchQueue.main.async { [self] in
                guard isOfSite else { return open(chat) }
                forSite { $0.userNotificationCenter?(center, didReceive: response, withCompletionHandler: {}) }
            }
            done()
        }

        func forSite(_ click: @escaping (any UNUserNotificationCenterDelegate) -> Void) {
            if let engine { click(engine) } else { early.append(click) }
        }

        /// A site's shows also while Selancar is in front, as in other browsers. Selancar's own are only sent when no
        /// window would show them.
        nonisolated func userNotificationCenter(
            _: UNUserNotificationCenter, willPresent _: UNNotification,
            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            done([.banner, .list, .sound])
        }

        private func open(_ chat: String?) {
            NSApp.activate(ignoringOtherApps: true)
            if let chat { center?.openRun(chat) }
        }
    }
}

extension ShellModel {
    /// Allowing a site is not enough: macOS has its own yes for all of Selancar.
    func siteMayNotify() {
        Task {
            guard await News.mayNotify() == false else { return }
            notify(
                Notice(
                    text: say("macOS does not let Selancar show notifications"), kind: "notifications", length: .important,
                    action: (say("Open System Settings"), { News.openSystemSettings() })))
        }
    }
}
