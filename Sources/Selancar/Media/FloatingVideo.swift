import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The window of a floating video. Chromium draws the video into it, and everything around it is ours: where it stands, how
/// it comes and goes, and its buttons. There is one at a time in the whole app.
@Observable
final class FloatingVideo {
    let id: TabID
    @ObservationIgnored private unowned let shell: ShellModel
    @ObservationIgnored let window: FloatingWindow
    @ObservationIgnored private let stage: FloatingStage
    @ObservationIgnored private var spring: FrameSpring?
    @ObservationIgnored private var place: FloatingPlace
    /// The page was so large when the video left it, and there it was in it.
    @ObservationIgnored private var home: (page: CGSize, place: CGRect)?
    @ObservationIgnored private var video: CGSize
    @ObservationIgnored private var isThere = false
    @ObservationIgnored private var isLeaving = false
    @ObservationIgnored private var watch: (any NSObjectProtocol)?

    private(set) var canSkipAd = false
    private(set) var captions: PageCaptions?
    private(set) var size: CGSize = .zero
    /// The pointer is on it, or the keyboard.
    private(set) var isUsed = false
    @ObservationIgnored private var isPointedAt = false
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var clicking: Task<Void, Never>?

    private var page: (any PageMediaSource)? { shell.store.models[id]?.page?.engine as? any PageMediaSource }
    private var pageView: NSView? { page?.view }
    private var main: NSWindow? { (shell.stage as? NSView)?.window }
    private var item: MediaItem? { shell.media.items[id] }

    /// Who does not move the pointer wants to see the video.
    @ObservationIgnored var patience = Duration.seconds(2.5)

    init(id: TabID, _ floating: PageFloating, in shell: ShellModel) {
        (self.id, self.shell, video) = (id, shell, floating.video)
        place = Preferences.floatingPlace
        window = FloatingWindow()
        stage = FloatingStage(video: floating.view)
        window.contentView = stage
        window.owner = self
        stage.radius = shell.space.look.style.radius(Theme.cardRadius)
        stage.controls = HostView(
            rootView: AnyView(
                FloatingControls(shell: shell, video: self).ruledRing().themed(shell.space.look).environment(shell.motion)
                    .environment(\.colorScheme, .dark)))
        stage.pointed = { [weak self] in self?.pointer(isInside: $0) }
        if let page = pageView, page.bounds.width > 0, floating.place.width > 0 { home = (page.bounds.size, floating.place) }
        // It belongs to a corner of the page, so it goes along with its window.
        watch = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: .main) {
            [weak self] note in
            let moved = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                if let self, moved == self.main.map(ObjectIdentifier.init) { self.follow(slides: false) }
            }
        }
        update(floating)
    }

    isolated deinit { stopWatching() }

    private func stopWatching() {
        watch.map(NotificationCenter.default.removeObserver)
        watch = nil
    }

    /// Of the video, as it is seen.
    var shape: CGFloat { video.height > 0 ? video.width / video.height : 0 }

    // MARK: What the engine says

    func update(_ floating: PageFloating) {
        if canSkipAd != floating.canSkipAd { canSkipAd = floating.canSkipAd }
        let isOther = video != floating.video
        video = floating.video
        guard isThere else {
            if floating.isDrawn { appear() } else { prepare() }
            return
        }
        // The next video of a list has other proportions.
        if isOther { move(to: resting(on: screen), with: .makeRoom) }
    }

    func update(_ captions: PageCaptions?) { if self.captions != captions { self.captions = captions } }

    // MARK: Coming and going

    /// Behind everything, so that the first picture is drawn in the right size.
    private func prepare() {
        guard !window.isVisible else { return }
        set(resting(on: screen))
        window.alphaValue = 0
        window.orderFrontRegardless()
    }

    private func appear() {
        prepare()
        isThere = true
        let end = resting(on: screen)
        // From its place in the page into the corner. Someone who floats it there sees it leave.
        if shell.motion.effects != .reduced, let start = placeInPage {
            set(start, scales: true)
            window.alphaValue = 1
            move(to: end, with: .makeRoom)
        } else {
            set(end)
            fade(to: 1)
        }
        window.invalidateShadow()
        AccessibilityNotification.Announcement(say("The video floats now")).post()
    }

    /// The video is in its page again, or closed. The page never waits for this: it shows the video already.
    func leave(toPage: Bool) {
        clicking?.cancel()
        resting?.cancel()
        stopWatching()
        window.ignoresMouseEvents = true
        if isUsed { isUsed = false }
        let window = window
        isLeaving = true
        guard isThere, window.isVisible else { return finish() }
        if toPage, shell.motion.effects != .reduced, let end = placeInPage {
            move(to: end, with: .slide) { [self] in finish() }
        } else {
            fade(to: 0) { [self] in finish() }
        }
    }

    private func finish() {
        spring?.stop()
        spring = nil
        window.orderOut(nil)
        window.contentView = nil
        stage.controls = nil
        window.owner = nil
    }

    private func fade(to alpha: CGFloat, then done: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup {
            $0.duration = MotionToken.fade * shell.motion.slowness
            window.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { done?() }
        }
    }

    // MARK: Its place

    private var screen: NSScreen? {
        if case .page = place.spot, let screen = main?.screen { return screen }
        return window.isVisible ? window.screen : main?.screen ?? .main
    }

    /// What is free of the window. Nil when nobody can see it: it is in the Dock, or shows another profile.
    private var free: CGRect? {
        guard let main, main.isVisible, !main.isMiniaturized else { return nil }
        return shell.stage?.freeOnScreen
    }

    /// Where the video is in its page, when that page is as large as it was. Its page may be one of two side by side.
    private var placeInPage: CGRect? {
        guard let main, let free, let home, let view = pageView else { return nil }
        let isThere = shell.store.idsInView.contains(id) && view.window === main
        guard let page = isThere ? main.convertToScreen(view.convert(view.bounds, to: nil)) : shell.stage?.pageOnScreen,
            abs(home.page.width - page.width) < 1, abs(home.page.height - page.height) < 1
        else { return nil }
        let place = CGRect(
            x: page.minX + home.place.minX, y: page.maxY - home.place.maxY, width: home.place.width, height: home.place.height)
        return place.intersects(free) ? place : nil
    }

    private func resting(on screen: NSScreen?) -> CGRect {
        let room = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return place.frame(
            of: place.size(of: video, on: room.size), page: free, covered: shell.stage.map { [$0.inputOnScreen] } ?? [],
            screen: room)
    }

    /// The window moved, or something came beside its page.
    func follow(slides: Bool = true) {
        guard isThere, !isLeaving, !stage.isHeld, case .page = place.spot, free != nil else { return }
        let end = resting(on: screen)
        guard end != (spring?.end ?? window.frame) else { return }
        if slides { move(to: end, with: .slide) } else { set(end) }
    }

    private func set(_ frame: CGRect, scales: Bool = false) {
        spring?.stop()
        spring = nil
        page?.floatingMoves(scales)
        window.setFrame(frame, display: true)
        size = frame.size
    }

    private func move(to end: CGRect, with token: MotionToken, then done: (@MainActor @Sendable () -> Void)? = nil) {
        guard shell.motion.effects != .reduced else {
            set(end)
            done?()
            return
        }
        page?.floatingMoves(true)
        let response = token.response * shell.motion.slowness
        // It goes on from where it is, as fast as it is.
        let old = spring
        old?.stop()
        spring = FrameSpring(window, to: end, velocity: old?.velocity ?? .zero, response: response, damping: token.damping) {
            [weak self] frame, isOver in
            guard let self else { return }
            if size != frame.size { size = frame.size }
            guard isOver else { return }
            spring = nil
            page?.floatingMoves(false)
            window.invalidateShadow()
            done?()
        }
    }

    // MARK: The hand

    func held() {
        spring?.stop()
        spring = nil
        clicking?.cancel()
    }

    func dragged(to origin: CGPoint) { window.setFrameOrigin(origin) }

    /// - Parameter velocity: In points for each second. It goes on a little in its direction, as something with weight does.
    func dropped(velocity: CGVector) {
        let screen = window.screen ?? screen
        guard let room = screen?.visibleFrame else { return }
        let thrown = window.frame.offsetBy(dx: velocity.dx * 0.12, dy: velocity.dy * 0.12)
        place.drop(thrown, page: free, screen: room)
        Preferences.floatingPlace = place
        move(to: resting(on: screen), with: .drop)
    }

    func pulled(at corner: FloatingPlace.Corner, to point: CGPoint) {
        page?.floatingMoves(true)
        let room = (window.screen ?? screen)?.visibleFrame.size ?? window.frame.size
        let frame = FloatingPlace.pulled(window.frame, at: corner, to: point, video: video, screen: room)
        window.setFrame(frame, display: true)
        size = frame.size
    }

    func sized() {
        page?.floatingMoves(false)
        window.invalidateShadow()
        place.keep(window.frame.size)
        dropped(velocity: .zero)
    }

    /// One click plays or pauses. Two go back, and then the video goes on as if there had been none.
    func clicked(_ count: Int) {
        if count >= 2 {
            // The first one did something already when the second came late.
            if clicking == nil { toggle() }
            clicking?.cancel()
            clicking = nil
            return goBack()
        }
        clicking?.cancel()
        clicking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(min(NSEvent.doubleClickInterval, 0.22)))
            guard !Task.isCancelled, let self else { return }
            clicking = nil
            toggle()
        }
    }

    private func pointer(isInside: Bool) {
        isPointedAt = isInside
        use(isInside)
    }

    /// The buttons are there while somebody uses it.
    func use(_ isUsed: Bool) {
        resting?.cancel()
        let isUsed = isUsed || window.isKeyWindow
        if self.isUsed != isUsed { withAnimation(shell.motion.fade) { self.isUsed = isUsed } }
        guard isUsed, !window.isKeyWindow else { return }
        resting = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled, let self, !shell.media.isScrubbing, !stage.isHeld else { return }
            withAnimation(shell.motion.fade) { self.isUsed = false }
        }
    }

    // MARK: Buttons

    func toggle() {
        guard let media = item?.media else { return }
        if media.abilities.contains(.play) { shell.media.toggle(id) } else { page?.floating(.toggle) }
    }

    func goBack() { shell.media.goBack(to: id) }
    func close() { shell.media.closeFloating(id) }
    func skipAd() { page?.floating(.skipAd) }
    func giveKeyboardBack() { main?.makeKey() }
    func toggleCaptions() { page?.setCaptions(captions?.isOn != true) }

    /// - Returns: Whether the key means something here.
    func key(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let can = item?.media.abilities ?? []
        use(true)
        switch event.specialKey {
        case .leftArrow where can.contains(.step): shell.media.send(.step(by: -10), to: id)
        case .rightArrow where can.contains(.step): shell.media.send(.step(by: 10), to: id)
        case .carriageReturn, .enter: goBack()
        default:
            switch event.charactersIgnoringModifiers {
            case " ", "k": toggle()
            case "m": shell.store.setMuted(!shell.store.isMuted(id), id)
            case "c" where captions != nil: toggleCaptions()
            case "\u{1B}": window.giveKeyboardBack()
            default: return false
            }
        }
        return true
    }
}

/// Never the main window, and a click on a button takes the keyboard from nobody.
final class FloatingWindow: NSPanel {
    fileprivate(set) weak var owner: FloatingVideo?

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 384, height: 216), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        level = HandsOff.staysBehind ? HandsOff.level : .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .participatesInCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // The video goes on being seen when the rest of Selancar is hidden.
        canHide = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        title = say("Floating Video")
        setAccessibilityLabel(say("Floating Video"))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) { if owner?.key(event) != true { super.keyDown(with: event) } }
    override func cancelOperation(_ sender: Any?) { giveKeyboardBack() }

    override func becomeKey() {
        super.becomeKey()
        owner?.use(true)
    }
    override func resignKey() {
        super.resignKey()
        owner?.use(false)
    }

    func giveKeyboardBack() { owner?.giveKeyboardBack() }
}

/// The video with round corners, and the buttons over it.
final class FloatingStage: NSView {
    private let room = NSView()
    private let video: NSView
    var controls: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let controls { addSubview(controls) }
            needsLayout = true
        }
    }
    var radius: CGFloat = 12 { didSet { room.layer?.cornerRadius = radius } }
    var pointed: (Bool) -> Void = { _ in }
    var isHeld = false
    private var area: NSTrackingArea?

    init(video: NSView) {
        self.video = video
        super.init(frame: CGRect(x: 0, y: 0, width: 384, height: 216))
        wantsLayer = true
        room.wantsLayer = true
        room.layer?.cornerCurve = .continuous
        room.layer?.masksToBounds = true
        room.layer?.backgroundColor = NSColor.black.cgColor
        addSubview(room)
        room.addSubview(video)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func layout() {
        super.layout()
        room.frame = bounds
        video.frame = room.bounds
        controls?.frame = bounds
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutSubtreeIfNeeded()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { pointed(true) }
    override func mouseMoved(with event: NSEvent) { pointed(true) }
    override func mouseExited(with event: NSEvent) { if !isHeld { pointed(false) } }
}

/// Everything on the video that is no button: it is dragged there, pulled larger at its corners, and clicked.
struct FloatingHandle: NSViewRepresentable {
    let video: FloatingVideo
    func makeNSView(context: Context) -> FloatingHandleView { FloatingHandleView(video) }
    func updateNSView(_ view: FloatingHandleView, context: Context) {}
}

final class FloatingHandleView: NSView {
    private weak var video: FloatingVideo?
    private var corner: FloatingPlace.Corner?
    /// Where the hand took it, from its lower left.
    private var grip = CGPoint.zero
    private var trail: [(time: TimeInterval, place: CGPoint)] = []
    private var isDragging = false

    private static let reach: CGFloat = 16
    /// A hand that shakes still clicks.
    private static let slack: CGFloat = 4

    init(_ video: FloatingVideo) {
        self.video = video
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func corner(at point: CGPoint) -> FloatingPlace.Corner? {
        FloatingPlace.Corner.allCases.first {
            let there = $0.point(of: bounds)
            return abs(there.x - point.x) <= Self.reach && abs(there.y - point.y) <= Self.reach
        }
    }

    override func resetCursorRects() {
        guard #available(macOS 15, *) else { return }
        for corner in FloatingPlace.Corner.allCases {
            let there = corner.point(of: bounds)
            let place = CGRect(
                x: corner.isRight ? there.x - Self.reach : there.x, y: corner.isTop ? there.y - Self.reach : there.y,
                width: Self.reach, height: Self.reach)
            let position: NSCursor.FrameResizePosition =
                switch corner {
                case .topLeft: .topLeft
                case .topRight: .topRight
                case .bottomLeft: .bottomLeft
                case .bottomRight: .bottomRight
                }
            addCursorRect(place, cursor: .frameResize(position: position, directions: .all))
        }
    }

    /// Of the screen, because the window moves below the pointer.
    private func pointer(_ event: NSEvent) -> CGPoint {
        window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? .zero
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let video else { return }
        let point = pointer(event)
        corner = corner(at: convert(event.locationInWindow, from: nil))
        if let corner {
            let there = corner.point(of: window.frame)
            grip = CGPoint(x: point.x - there.x, y: point.y - there.y)
        } else {
            grip = CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY)
        }
        (trail, isDragging) = ([(event.timestamp, point)], false)
        if event.clickCount < 2 { video.held() }
        (window.contentView as? FloatingStage)?.isHeld = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let video, let start = trail.first?.place else { return }
        let point = pointer(event)
        if !isDragging, hypot(point.x - start.x, point.y - start.y) < Self.slack { return }
        isDragging = true
        trail.append((event.timestamp, point))
        trail.removeAll { event.timestamp - $0.time > 0.1 }
        let place = CGPoint(x: point.x - grip.x, y: point.y - grip.y)
        if let corner { video.pulled(at: corner, to: place) } else { video.dragged(to: place) }
    }

    override func mouseUp(with event: NSEvent) {
        (window?.contentView as? FloatingStage)?.isHeld = false
        guard let video else { return }
        guard isDragging else { return video.clicked(event.clickCount) }
        isDragging = false
        if corner != nil { return video.sized() }
        // A hand that stopped before it let go throws nothing.
        var velocity = CGVector.zero
        if let first = trail.first, let last = trail.last, last.time > first.time, event.timestamp - last.time < 0.05 {
            let time = last.time - first.time
            velocity = CGVector(dx: (last.place.x - first.place.x) / time, dy: (last.place.y - first.place.y) / time)
        }
        video.dropped(velocity: velocity)
    }
}

/// Moves a window as a spring does. It can be stopped at any moment, and the next one goes on as fast.
final class FrameSpring: NSObject {
    struct Speed {
        var x = 0.0, y = 0.0, width = 0.0, height = 0.0
        static let zero = Speed()
    }

    let end: CGRect
    private(set) var velocity: Speed
    private weak var window: NSWindow?
    private var now: (x: Double, y: Double, width: Double, height: Double)
    private let stiffness: Double, damping: Double
    private let step: (CGRect, Bool) -> Void
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    init(
        _ window: NSWindow, to end: CGRect, velocity: Speed, response: Double, damping: Double,
        step: @escaping (CGRect, Bool) -> Void
    ) {
        (self.window, self.end, self.velocity, self.step) = (window, end, velocity, step)
        let spring = LayerSpring(response: response, damping: damping)
        (stiffness, self.damping) = (spring.stiffness, spring.damping)
        let frame = window.frame
        now = (frame.midX, frame.midY, frame.width, frame.height)
        super.init()
        let link = window.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let window else { return stop() }
        // Small steps, so it is the same movement on a slow display and after a moment without pictures.
        var left = min(link.targetTimestamp - (last ?? link.timestamp), 0.1)
        last = link.targetTimestamp
        while left > 0 {
            let part = min(left, 1 / 240.0)
            left -= part
            pull(&now.x, &velocity.x, end.midX, part)
            pull(&now.y, &velocity.y, end.midY, part)
            pull(&now.width, &velocity.width, end.width, part)
            pull(&now.height, &velocity.height, end.height, part)
        }
        let far = max(abs(now.x - end.midX), abs(now.y - end.midY), abs(now.width - end.width), abs(now.height - end.height))
        let fast = max(abs(velocity.x), abs(velocity.y), abs(velocity.width), abs(velocity.height))
        let isOver = far < 0.5 && fast < 12
        let frame =
            isOver
            ? end : CGRect(x: now.x - now.width / 2, y: now.y - now.height / 2, width: now.width, height: now.height)
        window.setFrame(frame, display: true)
        if isOver { stop() }
        step(frame, isOver)
    }

    private func pull(_ value: inout Double, _ speed: inout Double, _ end: Double, _ time: Double) {
        speed += ((end - value) * stiffness - speed * damping) * time
        value += speed * time
    }
}
