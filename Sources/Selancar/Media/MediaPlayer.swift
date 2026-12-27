import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What plays in one tab, as the player shows it.
@Observable
final class MediaItem: Identifiable {
    let id: TabID
    fileprivate(set) var media: PageMedia
    fileprivate(set) var cover: CGImage?
    /// The strongest color of the cover. Nil without one.
    fileprivate(set) var color: Shade?
    /// The video itself, while somebody looks at it here.
    fileprivate(set) var picture: CGImage?
    @ObservationIgnored fileprivate var reading: Task<Void, Never>?

    init(id: TabID, media: PageMedia) { (self.id, self.media) = (id, media) }

    /// For the log of a rehearsal.
    var facts: String {
        let place = media.position.map { "\(MediaColor.time($0.seconds(at: Date()))) of \(MediaColor.time($0.length))" } ?? "live"
        let kind = "\(media.isCall ? "call" : media.hasVideo ? "video" : "sound")\(media.isFloating ? ", floats" : "")"
        return "\(media.title) | \(media.artist) | \(kind) | \(media.isPlaying ? "plays" : "stands") | \(place)"
            + " | can \(media.abilities.rawValue) | microphone \(media.microphoneIsOn), camera \(media.cameraIsOn)"
            + " | cover \(cover != nil), color \(color != nil), picture \(picture != nil)"
    }
}

/// Everything that plays in the tabs of one window. Which rows there are says `MediaList`, and what plays says the media
/// session of each page. Nothing here runs while nothing changes.
@Observable
final class MediaPlayer {
    @ObservationIgnored private unowned let shell: ShellModel
    private(set) var rows: [TabID] = []
    private(set) var items: [TabID: MediaItem] = [:]
    /// The row that shows everything.
    private(set) var open: TabID?
    /// Below its button, when there is no sidebar.
    private(set) var isPanelOpen = false
    /// It opens downward. Longer than the panel is open, so nothing turns around while it fades away.
    private(set) var hangs = false
    /// Where the keyboard should go. Goes up with every wish.
    private(set) var focusWish = 0
    /// How high the player is right now. Clicks above it are for the tabs.
    @ObservationIgnored var height: CGFloat = 0
    @ObservationIgnored var isScrubbing = false { didSet { if !isScrubbing, !isInside { pointer(on: nil) } } }

    @ObservationIgnored private var list = MediaList()
    @ObservationIgnored private var isInside = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var again: Task<Void, Never>?
    /// The window of a floating video.
    @ObservationIgnored private(set) var floating: FloatingVideo?
    /// Its window was closed by hand, so nothing glides back into the page.
    @ObservationIgnored private var isClosing: TabID?
    @ObservationIgnored private var clicks: Any?

    /// Passing on the way to something else opens nothing.
    static let rest = Duration.milliseconds(140)
    /// Leaving by accident is forgiven.
    static let patience = Duration.milliseconds(260)

    init(shell: ShellModel) { self.shell = shell }

    isolated deinit { stopListening() }

    // MARK: What plays

    /// Something changed in one page.
    func changed(_ id: TabID) {
        let store = shell.store
        // Nobody asked to hear a tab AI opened.
        guard let page = store.models[id]?.page?.engine as? any PageMediaSource, let media = page.media,
            store.tabs[id]?.task == nil
        else { return forget(id) }
        let item = items[id] ?? MediaItem(id: id, media: media)
        if items[id] == nil { items[id] = item }
        if item.media != media { item.media = media }
        take(page.mediaCover, for: item)
        list.update(id, Self.sound(media), at: Date())
        showFloating(id, of: page)
        arrange()
        watch()
    }

    static func sound(_ media: PageMedia) -> MediaList.Sound {
        MediaList.Sound(
            isPlaying: media.isPlaying, isCall: media.isCall, isVideo: media.hasVideo, isFloating: media.isFloating,
            canFloat: media.abilities.contains(.float))
    }

    func forget(_ id: TabID) {
        // Between two videos a page can say nothing for a moment, and its window stays.
        if floating?.id == id, (shell.store.models[id]?.page?.engine as? any PageMediaSource)?.floating == nil {
            floating?.leave(toPage: false)
            floating = nil
        }
        guard items[id] != nil else { return }
        items[id]?.reading?.cancel()
        items[id] = nil
        list.forget(id)
        arrange()
    }

    /// Another tab is in view, or one came from another window.
    func viewChanged() {
        let store = shell.store
        for (id, model) in store.models where items[id] == nil {
            if (model.page?.engine as? any PageMediaSource)?.media != nil { changed(id) }
        }
        let inView = Set(store.idsInView),
            returns = floating.flatMap { inView.contains($0.id) && !list.isInView($0.id) ? $0.id : nil }
        for move in list.show(inView, floats: shell.look.floatsVideos) {
            switch move {
            case .float(let id): if !store.isMuted(id) { floatByItself(id) }
            case .land(let id): if id != returns { land(id) }
            }
        }
        // Also between two videos, when the page says for a moment that nothing plays.
        if let returns { land(returns) }
        arrange()
    }

    /// Between an ad and its video, or two videos of a list, there is nothing to float for a moment. So it is asked again.
    private func floatByItself(_ id: TabID) {
        send(.floatByItself, to: id)
        again?.cancel()
        again = Task { [weak self] in
            for _ in 0..<3 {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self, let item = items[id], !item.media.isFloating, !list.isInView(id),
                    floating == nil, !list.refusesFloating(id)
                else { return }
                if item.media.isPlaying { send(.floatByItself, to: id) }
            }
        }
    }

    private func arrange() {
        let now = Date(), rows = list.rows(at: now)
        leaving?.cancel()
        if let next = list.nextLeave(at: now) {
            leaving = Task { [weak self] in
                try? await Task.sleep(for: .seconds(next.timeIntervalSince(now) + 0.1))
                if !Task.isCancelled { self?.arrange() }
            }
        }
        guard rows != self.rows else { return }
        withAnimation(shell.motion.move(.makeRoom) ?? shell.motion.fade) {
            self.rows = rows
            if let open, !rows.contains(open) { self.open = nil }
        }
        if rows.isEmpty {
            height = 0
            closePanel()
        }
        shell.stage?.arrange(shell.motion.layerSpring(.makeRoom))
        watch()
    }

    /// Its color is worked out once for each cover, and never where the window is drawn.
    private func take(_ cover: CGImage?, for item: MediaItem) {
        guard item.cover !== cover else { return }
        item.cover = cover
        item.reading?.cancel()
        guard let cover else { return item.color = nil }
        item.reading = Task { [weak item] in
            let color = await Self.color(of: cover)
            if !Task.isCancelled { item?.color = color }
        }
    }

    @concurrent private static func color(of cover: CGImage) async -> Shade? {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cover, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? MediaColor.of(pixels) : nil
    }

    // MARK: Buttons

    func send(_ action: PageMediaAction, to id: TabID) {
        if action == .float { list.allowFloating(id) }
        (shell.store.models[id]?.page?.engine as? any PageMediaSource)?.media(action)
    }

    func toggle(_ id: TabID) {
        guard let item = items[id] else { return }
        send(item.media.isPlaying ? .pause : .play, to: id)
    }

    func toggleFloating(_ id: TabID) {
        if items[id]?.media.isFloating == true { land(id) } else { send(.float, to: id) }
    }

    /// Only for something that stands still. A row that plays has a pause button.
    func close(_ id: TabID) {
        list.close(id)
        arrange()
    }

    func go(to id: TabID) {
        closePanel()
        shell.comeForward(with: id)
    }

    // MARK: The floating window

    private func land(_ id: TabID) { send(.land, to: id) }

    /// The window comes and goes with the video of the page, whoever asked for it: a button, another tab or the page itself.
    private func showFloating(_ id: TabID, of page: any PageMediaSource) {
        guard let now = page.floating else {
            guard let floating, floating.id == id else { return }
            self.floating = nil
            return floating.leave(toPage: list.isInView(id) && isClosing != id)
        }
        if let floating, floating.id == id {
            floating.update(now)
        } else {
            floating?.leave(toPage: false)
            isClosing = nil
            floating = FloatingVideo(id: id, now, in: shell)
        }
        floating?.update(page.captions)
    }

    /// The person closes it, so it stays closed for this tab. The video stands still, as in Chrome, Safari and Dia.
    func closeFloating(_ id: TabID) {
        list.refuseFloating(id)
        isClosing = id
        (shell.store.models[id]?.page?.engine as? any PageMediaSource)?.floating(.close)
    }

    /// Out of the window and into the page, which is in front then.
    func goBack(to id: TabID) {
        let wasInView = list.isInView(id)
        go(to: id)
        // Nothing came into view that would bring it back by itself.
        if wasInView { land(id) }
    }

    /// The video of this tab, or of the tab in view, can leave its page or does so already.
    func canFloat(_ id: TabID?) -> Bool {
        guard let media = (id ?? shell.store.activeID).flatMap({ items[$0]?.media }) else { return false }
        return media.isFloating || (media.hasVideo && !media.isCall && media.abilities.contains(.float))
    }
    func isFloating(_ id: TabID?) -> Bool { (id ?? shell.store.activeID).flatMap { items[$0]?.media.isFloating } == true }

    func toggleFloatingInView() {
        if let floating { return goBack(to: floating.id) }
        if let id = shell.store.activeID, canFloat(id) { toggleFloating(id) }
    }

    // MARK: Opening

    /// The pointer is on this row, or on none.
    func pointer(on id: TabID?) {
        isInside = id != nil
        waiting?.cancel()
        // A tab that is held passes over it.
        guard shell.cancelHold == nil, !isScrubbing, id != open else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: id == nil ? Self.patience : Self.rest)
            if !Task.isCancelled { self?.show(id) }
        }
    }

    /// Everything about one row, or only the small lines.
    func show(_ id: TabID?) {
        waiting?.cancel()
        guard id != open else { return }
        withAnimation(shell.motion.move(.makeRoom) ?? shell.motion.fade) { open = id }
        watch()
    }

    /// Pictures of a video are made only while the row is open, and not beside its floating window.
    private func watch() {
        for (id, item) in items {
            guard let page = shell.store.models[id]?.page?.engine as? any PageMediaSource else { continue }
            let isWanted = id == open && item.media.hasVideo && !item.media.isFloating && rows.contains(id)
            page.watchVideo(isWanted ? { [weak item] in item?.picture = $0 } : nil)
            if !isWanted, item.picture != nil { item.picture = nil }
        }
    }

    /// For the keyboard: opens the newest one and goes to its first button.
    func focus() {
        guard let last = rows.last else { return }
        if !shell.isSidebarInView { openPanel() }
        show(last)
        focusWish += 1
        shell.stage?.focusPlayer()
    }

    // MARK: Below the button

    func togglePanel() { if isPanelOpen { closePanel() } else { openPanel() } }

    private func openPanel() {
        guard !isPanelOpen, !rows.isEmpty else { return }
        (isPanelOpen, hangs) = (true, true)
        // Alone it is what the person came for.
        open = rows.count == 1 ? rows.first : nil
        watch()
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.shell.stage?.isInPlayer(event) != true else { return }
                self.closePanel()
            }
            return event
        }
        shell.stage?.showPlayer(true)
    }

    func closePanel() {
        guard isPanelOpen else { return }
        isPanelOpen = false
        show(nil)
        stopListening()
        shell.stage?.showPlayer(false)
    }

    /// The panel has faded away.
    func panelIsGone() { if !isPanelOpen, hangs { hangs = false } }

    private func stopListening() {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
    }

    // MARK: For the layout

    var closedHeight: CGFloat { CGFloat(min(rows.count, MediaList.mostRows)) * ShellLayout.playerRow }
    var isHeard: Bool { rows.contains { items[$0]?.media.isPlaying == true && !shell.store.isMuted($0) } }

    func shutDown() {
        waiting?.cancel()
        leaving?.cancel()
        again?.cancel()
        stopListening()
        floating?.leave(toPage: false)
        floating = nil
        for item in items.values { item.reading?.cancel() }
    }
}
