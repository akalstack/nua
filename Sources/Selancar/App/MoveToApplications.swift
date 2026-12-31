import AppKit
import SelancarCore

/// Opened straight from the disk image or from Downloads, Selancar offers once to move itself to Applications, and starts
/// again from there. Before anything else is there: no window, no engine, and none of the person's data is open yet.
enum MoveToApplications {
    static func offerOnce() {
        guard let moving = moving() else { return }
        let key = moving.place == .beside ? "askedToBeOne" : "askedToMoveIn"
        guard !Preferences.store.bool(forKey: key) else { return }
        // A Selancar that runs from there would lose its files.
        let mine = ProcessInfo.processInfo.processIdentifier
        guard
            !NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
                .contains(where: { $0.processIdentifier != mine })
        else { return }
        Preferences.store.set(true, forKey: key)
        let isYes =
            switch moving.place {
            case .diskImage:
                ask(
                    say("Move Nua to Applications?"), say("It runs from the disk image now, and could not update itself there."),
                    yes: say("Move to Applications"), no: say("Not Now"))
            case .downloads:
                ask(
                    say("Move Nua to Applications?"), say("It is in your Downloads folder now."),
                    yes: say("Move to Applications"), no: say("Not Now"))
            case .beside:
                ask(
                    say("Keep only the new version?"),
                    say(
                        "Selancar, the older version of Nua, is still in your Applications folder. The new one can take its place, so that the Dock and connected apps find it. The old one goes to the Trash."
                    ),
                    yes: say("Keep the New One"), no: say("Not Now"))
            }
        guard isYes else { return }
        do {
            // Only what is whole and signed gets rid of the mark that macOS gave the download.
            guard OwnSignature.isWhole else { throw CocoaError(.fileReadCorruptFile) }
            try move(moving)
            startAgain(moving.to)
        } catch {
            _ = ask(
                say("Nua could not be moved"), say("Drag it to the Applications folder in Finder."), yes: say("OK"), no: nil)
        }
    }

    private static func moving() -> MovingIn? {
        let app = original(of: Bundle.main.bundleURL), applications = URL(filePath: "/Applications", directoryHint: .isDirectory)
        let there = [MovingIn.oldFileName, MovingIn.fileName].compactMap { name in
            Bundle(url: applications.appending(path: name)).map { (name, $0) }
        }
        let ours = there.filter { $0.1.bundleIdentifier == Bundle.main.bundleIdentifier }
        return MovingIn(
            app: app, home: FileManager.default.homeDirectoryForCurrentUser,
            isReadOnly: (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false,
            version: version(of: Bundle.main) ?? "",
            installed: Dictionary(uniqueKeysWithValues: ours.compactMap { name, app in version(of: app).map { (name, $0) } }),
            isTaken: there.contains { $0.0 == MovingIn.fileName } && !ours.contains { $0.0 == MovingIn.fileName })
    }

    private static func version(of bundle: Bundle) -> String? {
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// macOS runs what was just downloaded from a copy that cannot be written to, and only Security knows from where.
    private static func original(of app: URL) -> URL {
        typealias Ask = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard app.path.contains("/AppTranslocation/"),
            let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
            let name = dlsym(security, "SecTranslocateCreateOriginalPathForURL")
        else { return app }
        return unsafeBitCast(name, to: Ask.self)(app as CFURL, nil)?.takeRetainedValue() as URL? ?? app
    }

    /// The new one is complete beside the old one before that goes to the Trash.
    static func move(
        _ moving: MovingIn, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    )
        throws
    {
        let files = FileManager.default
        let new = moving.to.deletingLastPathComponent().appending(path: ".Nua-\(UUID().uuidString).app")
        do {
            try files.copyItem(at: moving.from, to: new)
            // The person has opened it already, and macOS has checked it. With the mark it would run from a copy again.
            unmark(new)
            if files.fileExists(atPath: moving.to.path) { try trash(moving.to) }
            try files.moveItem(at: new, to: moving.to)
        } catch {
            try? files.removeItem(at: new)
            throw error
        }
        if moving.place != .diskImage { try? trash(moving.from) }
    }

    private static func unmark(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// It opens once this one has ended, so there are never two.
    private static func startAgain(_ app: URL) -> Never {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        wait.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh",
            "\(ProcessInfo.processInfo.processIdentifier)", app.path,
        ]
        try? wait.run()
        exit(0)
    }

    /// An alert of macOS itself. One of AppKit would make the app object, and Chromium needs to make its own.
    private static func ask(_ title: String, _ words: String, yes: String, no: String?) -> Bool {
        var answer: CFOptionFlags = 0
        let icon = Bundle.main.url(forResource: "Selancar", withExtension: "icns")
        CFUserNotificationDisplayAlert(
            0, kCFUserNotificationPlainAlertLevel, icon as CFURL?, nil, nil, title as CFString, words as CFString,
            yes as CFString, no as CFString?, nil, &answer)
        return answer & 3 == kCFUserNotificationDefaultResponse
    }
}
