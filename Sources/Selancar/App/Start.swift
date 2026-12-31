import AppKit
import SelancarChromium
import SelancarEngine

/// All that the program itself does, see Sources/SelancarMain. The app is a library, so that the tests use the same
/// compiled files. A program would be compiled a second time for them.
public func startSelancar() {
    AppFolders.isTheApp = true
    // Whoever starts an app that people use gives it nothing: no choices, and no environment.
    if !LaunchOptions.takesAll { LaunchOptions.forgetStarter() }
    // Early: AppKit asks once how scroll bars look. After forgetStarter, which empties what a start was given.
    ScrollBars.start()
    if LaunchOptions.usesScratch {
        Preferences.useScratch()
    } else if let folder = LaunchOptions.dataFolder {
        Preferences.use(folder)
    }
    if LaunchOptions.staysBehind { HandsOff.dieQuietly() }
    AppLanguage.start()
    if LaunchOptions.isCommand { CommandLineMode.run() }
    // Not for the ones we try things with. Those are started by a script, and take options.
    if !LaunchOptions.takesAll, !LaunchOptions.usesScratch, !LaunchOptions.has("--background"), !LaunchOptions.isForSiteApp,
        !Background.willReturn()
    {
        MoveToApplications.offerOnce()
    }
    // After an update in the background, and beside a person who works on the same Mac. At login macOS says so only later.
    if LaunchOptions.isMeasured || LaunchOptions.has("--background") || Background.willReturn() { Front.startUnseen() }
    // An app with our Chromium inside runs on it. Without one, or with --webkit, WebKit shows the pages,
    // so the interface can be worked on without a Chromium build.
    if ChromiumEngine.isBundled, !LaunchOptions.has("--webkit") {
        var delegate: AppDelegate?
        let folder = AppFolders.root.appending(path: "Chromium", directoryHint: .isDirectory)
        let links = LinksFromOutside()
        links.listen()
        let code = ChromiumEngine.run(
            folder: folder, profile: WindowCenter.firstEngineFolder(), isTest: LaunchOptions.usesPretendKeychain,
            isApart: AppFolders.isApart,
            arguments: LaunchOptions.takesAll ? CommandLine.arguments : ["Nua"], isWhole: { OwnSignature.isWhole }
        ) {
            ChromiumEngine.staysBehind = LaunchOptions.staysBehind
            delegate = AppDelegate(engine: $0)
            $0.quitAsked = { $0 ? delegate?.startAgain() : delegate?.quit() }
            delegate?.start()
            links.open = { delegate?.application(NSApp, open: $0) }
            links.reopen = { delegate?.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) ?? false }
        }
        delegate?.cleanUp()
        exit(code)
    } else {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
