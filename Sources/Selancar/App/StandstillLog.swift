import AppKit
import SelancarCore
import SelancarEngine

/// Writes down when Selancar or a page stood still, so a freeze somebody met can be looked up later. Only in a small file on
/// this Mac, "standstills.log" beside the profiles. It is never sent, and it says nothing about what was open: no address, no
/// title, no name.
final class StandstillLog {
    static let shared = StandstillLog()

    enum Event: Equatable {
        /// The whole window did nothing for so long.
        case app(Double)
        /// Two fingers over a page, and something else got them.
        case scrollLost(String)
        /// The page that was scrolled took so long to say anything, or never did.
        case page(Double?)

        var words: String {
            switch self {
            case .app(let seconds): "Selancar stood still for \(Int(seconds * 1000)) ms"
            case .scrollLost(let cover): "a scroll over a page went to \(cover)"
            case .page(let seconds?): "a page answered after \(Int(seconds * 1000)) ms"
            case .page(nil): "a page did not answer for \(Int(StandstillLog.patience)) s"
            }
        }
    }

    static let longestTurn = 0.25, longestAnswer = 1.0, patience = 10.0
    private static let most = 64_000

    private var file: URL?
    private var busySince: Double?
    private var observers: [CFRunLoopObserver] = []
    private var lastLook = -Double.infinity
    private let queue = DispatchQueue(label: "standstills", qos: .utility)

    func start(file: URL = AppFolders.root.appending(path: "standstills.log")) {
        self.file = file
        guard observers.isEmpty else { return }
        observe([.afterWaiting], .min) { $0.busySince = CACurrentMediaTime() }
        observe([.beforeTimers], .min) {
            $0.finish()
            $0.busySince = CACurrentMediaTime()
        }
        observe([.beforeWaiting], .max) {
            $0.finish()
            $0.busySince = nil
        }
    }

    private func observe(_ activity: CFRunLoopActivity, _ order: CFIndex, _ body: @escaping @MainActor (StandstillLog) -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(nil, activity.rawValue, true, order) { [weak self] _, _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
        guard let observer else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        observers.append(observer)
    }

    private func finish() {
        guard let busySince else { return }
        let seconds = CACurrentMediaTime() - busySince
        if seconds > Self.longestTurn { note(.app(seconds)) }
    }

    // MARK: A scroll

    /// Two fingers begin to move over a page. Whether they reach it, and whether the page is there at all.
    /// - Parameter page: The one that is seen there.
    func scrollBegins(at point: CGPoint, over page: PageModel, in stage: StageView, isPrivate: Bool) {
        let view = page.engine.view
        guard file != nil, !isPrivate, view.bounds.contains(view.convert(point, from: stage)),
            CACurrentMediaTime() - lastLook > Self.patience
        else { return }
        lastLook = CACurrentMediaTime()
        let hit = stage.hitTest(stage.convert(point, to: stage.superview))
        // A card or a panel that lies there is what somebody scrolls then.
        if hit?.isDescendant(of: view) != true, stage.layer(at: point).map({ $0 <= .page }) ?? true {
            note(.scrollLost(hit.map { "\(type(of: $0))" } ?? "nothing"))
        }
        guard page.trouble == nil, let actions = page.engine as? any PageActions else { return }
        let start = CACurrentMediaTime()
        var isDone = false
        Task {
            _ = try? await actions.run("return ''", [:])
            let seconds = CACurrentMediaTime() - start
            if !isDone, seconds > Self.longestAnswer { note(.page(seconds)) }
            isDone = true
        }
        Task {
            try? await Task.sleep(for: .seconds(Self.patience))
            if !isDone { note(.page(nil)) }
            isDone = true
        }
    }

    // MARK: The file

    func note(_ event: Event) {
        guard let file else { return }
        let line = "\(Date.now.formatted(.iso8601)) \(event.words)\n"
        queue.async {
            // Only the line is written. In a bad moment there are many.
            let place = open(file.path(percentEncoded: false), O_WRONLY | O_APPEND | O_CREAT, 0o600)
            guard place >= 0 else { return }
            let handle = FileHandle(fileDescriptor: place, closeOnDealloc: true)
            try? handle.write(contentsOf: Data(line.utf8))
            guard let size = try? handle.seekToEnd(), size > Self.most, var text = try? Data(contentsOf: file) else { return }
            // Too long now: the older half goes, up to a whole line.
            text = text.suffix(Self.most / 2)
            if let end = text.firstIndex(of: 10) { text = text[text.index(after: end)...] }
            try? text.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
        }
    }

    /// Everything noted until now is in the file.
    func flush() { queue.sync {} }
}
