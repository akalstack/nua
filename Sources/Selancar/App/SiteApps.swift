import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Sites with a window and a Dock icon of their own. The engine makes them and shows their windows.
extension ShellModel {
    var canInstallApp: Bool {
        guard !space.isPrivate, view == .page, space.engine.siteApps != nil, let page = store.activePage, page.failure == nil
        else { return false }
        return page.origin == nil && ["http", "https"].contains(page.url?.scheme?.lowercased())
    }

    func installApp() {
        guard canInstallApp, let page = store.activePage, let engine = space.engine.siteApps else { return }
        Task {
            guard let app = await page.engine.installAsApp() else {
                return notify(Notice(text: say("This site could not be made an app"), kind: "siteApp"))
            }
            engine.openApp(app.id)
            // One that was there already only opens.
            guard app.isNew != false else { return }
            offerUndo(say("\(app.name) is an app now"), kind: "siteApp", undo: { Task { _ = await engine.removeApp(app.id) } })
        }
    }
}

enum SiteApps {
    /// One of them needs Selancar, also when no window of ours is open.
    static var areOpen: Bool {
        guard let own = Bundle.main.bundleIdentifier else { return false }
        return NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier?.hasPrefix(own + ".app.") == true }
    }
}

struct SiteAppSettings: View {
    let engine: any SiteAppEngine
    @State private var apps: [SiteApp] = []

    var body: some View {
        Section {
            if apps.isEmpty {
                Text(say("None yet. Open a site and choose Install as App in the File menu.")).words(12)
                    .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(apps) { app in
                LabeledContent {
                    Button(say("Open")) { engine.openApp(app.id) }.buttonStyle(.quiet)
                        .accessibilityLabel(say("Open \(app.name)"))
                    AskingButton(
                        title: say("Remove"), question: say("Remove the app \(app.name)?"),
                        words: say("Its icon and its window go. What the site keeps, such as your sign-in, stays."),
                        label: say("Remove \(app.name)")
                    ) {
                        Task {
                            _ = await engine.removeApp(app.id)
                            await read()
                        }
                    }
                    .buttonStyle(.quiet)
                } label: {
                    Text(app.name)
                    Text(URL(string: app.url)?.host() ?? app.url).words(12).foregroundStyle(Theme.quiet)
                }
            }
        } header: {
            Text(say("Sites as Apps"))
        } footer: {
            Text(say("They use the sign-ins of this profile, are in your Applications folder and need Selancar."))
                .modifier(SettingsFooter())
        }
        .settings(.siteApps)
        .task { await read() }
        // An app can also be removed in its own window.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in Task { await read() } }
    }

    private func read() async {
        let now = await engine.installed().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if now != apps { apps = now }
    }
}
