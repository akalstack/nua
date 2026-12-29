import AppKit
import SelancarCore
import SwiftUI

extension PointerDeed {
    var words: String {
        switch self {
        case .clicking: say("Clicking")
        case .typing: say("Typing")
        case .choosing: say("Choosing")
        case .adding: say("Adding a file")
        case .reading: say("Reading")
        case .asks: say("Asks you first")
        }
    }
}

/// Where AI points on a page, at one moment.
struct AgentPointing: Equatable {
    /// What is true of one page never travels to another.
    var tab: TabID?
    /// Nil hides it.
    var pointer: CGPoint?
    var target: CGRect?
    var deed: PointerDeed?
    /// Counts its clicks. Each new one gives a ripple.
    var clicks = 0
}

/// The arrow of AI on a page or on its small picture. Only layers move, so it glides on while the page or the window is busy.
struct AgentPointer: NSViewRepresentable {
    let pointing: AgentPointing
    /// How much smaller the page is drawn.
    var scale = 1.0
    @Environment(MotionSettings.self) private var motion

    func makeNSView(context: Context) -> AgentPointerView { AgentPointerView() }
    func updateNSView(_ view: AgentPointerView, context: Context) {
        view.isStill = motion.effects == .reduced
        view.show(pointing, scale: scale)
    }
}

/// AI's pointer over a page, wherever that page is shown. It is only there while AI has the page, and on the document it
/// pointed at.
struct AgentPointerOver: View {
    let shell: ShellModel
    let tab: TabID
    var scale = 1.0

    var body: some View {
        if let presence = shell.chats?.presences[tab] {
            let mark = shell.chats?.marks[tab], page = shell.store.models[tab]?.page
            let isHere = presence.document == nil || presence.document == page?.document
            let deed = mark == .needsAnswer ? .asks : presence.deed
            AgentPointer(
                pointing: isHere && mark != .paused
                    ? AgentPointing(
                        tab: tab, pointer: presence.pointer, target: presence.target, deed: deed, clicks: presence.clicks)
                    : AgentPointing(tab: tab, clicks: presence.clicks),
                scale: scale)
        }
    }
}

final class AgentPointerView: NSView {
    private let glow = CALayer()
    private let ripple = CALayer()
    /// The arrow and its words, which go together. Its place is the point of the click.
    private let mover = CALayer()
    private let arrow = CALayer()
    private let label = CALayer()
    private(set) var pointing = AgentPointing()
    private var scale = 1.0
    /// With Reduce Motion it is at its place at once.
    var isStill = false
    /// Another page than before is under it.
    private var isElsewhere = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for layer in [glow, ripple, mover] { self.layer?.addSublayer(layer) }
        for layer in [arrow, label] { mover.addSublayer(layer) }
        ripple.bounds.size = CGSize(width: 44, height: 44)
        ripple.cornerRadius = 22
        ripple.borderWidth = 2
        ripple.opacity = 0
        glow.cornerCurve = .continuous
        glow.shadowOffset = .zero
        glow.shadowRadius = 7
        for layer in [glow, mover] { layer.opacity = 0 }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(say("AI is working on this page"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Smaller on a small picture, but never too small to be seen.
    private var drawnScale: Double { scale >= 1 ? 1 : max(0.62, scale.squareRoot()) }
    /// Words would be larger than what they stand beside.
    private var hasRoomForWords: Bool { scale >= 0.6 }

    // MARK: Showing

    func show(_ next: AgentPointing, scale: Double = 1) {
        guard next != pointing || scale != self.scale else { return }
        let old = pointing, isNewScale = scale != self.scale
        (pointing, self.scale) = (next, scale)
        if isNewScale { draw() }
        isElsewhere = next.tab != old.tab
        if isElsewhere {
            for layer in [mover, glow, ripple, arrow] { layer.removeAllAnimations() }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        move(from: old, isNewScale: isNewScale)
        light()
        if next.deed != old.deed || next.target != old.target || next.pointer != old.pointer || isNewScale { showWords() }
        if next.clicks > old.clicks, next.pointer != nil, !isElsewhere { press() }
    }

    private func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }

    private func move(from old: AgentPointing, isNewScale: Bool) {
        guard let pointer = pointing.pointer else { return fade(mover, to: 0) }
        let to = place(pointer), now = mover.presentation()?.position ?? mover.position
        let wasThere = old.pointer != nil
        mover.position = to
        fade(mover, to: 1)
        guard old.pointer != pointer || isNewScale else { return }
        mover.removeAnimation(forKey: "way")
        guard wasThere, !isStill, !isElsewhere, !isNewScale else { return }
        let way = CGMutablePath()
        way.move(to: now)
        way.addQuadCurve(to: to, control: SoftArrow.bend(from: now, to: to))
        let glide = CAKeyframeAnimation(keyPath: "position"), pace = SoftArrow.pace
        glide.path = way
        glide.calculationMode = .paced
        glide.duration = SoftArrow.seconds(from: now, to: to)
        glide.timingFunction = CAMediaTimingFunction(
            controlPoints: Float(pace.x1), Float(pace.y1), Float(pace.x2), Float(pace.y2))
        mover.add(glide, forKey: "way")
    }

    private func light() {
        guard let target = pointing.target else { return fade(glow, to: 0) }
        let isNew = glow.opacity == 0
        glow.frame = CGRect(
            origin: place(target.origin), size: CGSize(width: target.width * scale, height: target.height * scale)
        )
        .insetBy(dx: -4, dy: -4)
        glow.cornerRadius = min(9, glow.bounds.height / 2)
        glow.shadowPath = CGPath(
            roundedRect: glow.bounds, cornerWidth: glow.cornerRadius, cornerHeight: glow.cornerRadius, transform: nil)
        if isNew { glow.removeAllAnimations() }
        fade(glow, to: 1)
    }

    private func fade(_ layer: CALayer, to opacity: Float) {
        guard layer.opacity != opacity else { return }
        guard !isElsewhere else { return layer.opacity = opacity }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.duration = 0.15
        layer.opacity = opacity
        layer.add(fade, forKey: "fade")
    }

    private func press() {
        guard !isStill, let pointer = pointing.pointer else { return }
        let down = CAKeyframeAnimation(keyPath: "transform.scale")
        (down.values, down.keyTimes, down.duration) = ([1, 0.84, 1], [0, 0.4, 1], 0.26)
        arrow.add(down, forKey: "press")
        ripple.position = place(pointer)
        let grow = CABasicAnimation(keyPath: "transform.scale"), leave = CABasicAnimation(keyPath: "opacity")
        (grow.fromValue, grow.toValue, leave.fromValue, leave.toValue) = (0.2, drawnScale, 0.85, 0)
        let wave = CAAnimationGroup()
        (wave.animations, wave.duration) = ([grow, leave], 0.42)
        wave.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ripple.add(wave, forKey: "ripple")
    }

    // MARK: Words

    private var labelWords = ""

    private func showWords() {
        let words = hasRoomForWords ? pointing.deed?.words ?? "" : ""
        if words != labelWords { drawLabel(words) }
        guard !words.isEmpty, let pointer = pointing.pointer else { return label.isHidden = true }
        let target = pointing.target.map {
            CGRect(origin: place($0.origin), size: CGSize(width: $0.width * scale, height: $0.height * scale)).insetBy(
                dx: -4, dy: -4)
        }
        let tip = place(pointer)
        guard let place = SoftArrow.label(label.bounds.size, tip: tip, target: target, in: bounds.size) else {
            return label.isHidden = true
        }
        label.isHidden = false
        label.position = CGPoint(x: (place.midX - tip.x).rounded(), y: (place.midY - tip.y).rounded())
    }

    private var pixels: Double { Double(window?.backingScaleFactor ?? 2) }
    private var colors: SoftArrow.Colors { SoftArrow.colors(for: Shade(Theme.accent.cg(in: self)) ?? .black) }

    private func drawLabel(_ words: String) {
        labelWords = words
        guard !words.isEmpty else { return label.contents = nil }
        let text = NSAttributedString(
            string: words,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .foregroundColor: NSColor(cgColor: SoftArrow.paper.cgColor) as Any,
            ])
        let room = text.size(), inner = CGSize(width: room.width.rounded(.up) + 18, height: room.height.rounded(.up) + 6)
        let size = CGSize(width: inner.width + 3, height: inner.height + 3), color = colors.label.cgColor
        label.bounds.size = size
        label.contentsScale = pixels
        label.contents = Self.image(size, pixels) { context in
            let box = CGRect(origin: CGPoint(x: 1.5, y: 1.5), size: inner)
            let shape = CGPath(roundedRect: box, cornerWidth: inner.height / 2, cornerHeight: inner.height / 2, transform: nil)
            context.addPath(shape)
            context.setStrokeColor(SoftArrow.paper.cgColor)
            context.setLineWidth(3)
            context.strokePath()
            context.addPath(shape)
            context.setFillColor(color)
            context.fillPath()
            text.draw(at: CGPoint(x: 10.5, y: 4.5))
        }
        label.shadowOpacity = 0.3
        label.shadowRadius = 3
        label.shadowOffset = CGSize(width: 0, height: 2)
        label.shadowPath = CGPath(
            roundedRect: CGRect(origin: .zero, size: size), cornerWidth: size.height / 2, cornerHeight: size.height / 2,
            transform: nil)
    }

    // MARK: Drawing

    override func updateLayer() { draw() }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    /// The page got another size, so what lit up is somewhere else now. The next step points anew.
    override func setFrameSize(_ size: NSSize) {
        let isNew = size != frame.size, had = frame.size != .zero
        super.setFrameSize(size)
        guard isNew, had else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade(glow, to: 0)
        showWords()
        CATransaction.commit()
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let accent = Theme.accent.cg(in: self), room = SoftArrowDrawing.room
        glow.backgroundColor = accent.copy(alpha: 0.15)
        glow.borderColor = DisplayNeeds.shared.increasesContrast ? accent : accent.copy(alpha: 0.35)
        glow.borderWidth = DisplayNeeds.shared.increasesContrast ? 2 : 1
        glow.shadowColor = accent
        glow.shadowOpacity = 0.35
        ripple.borderColor = accent
        let size = SoftArrowDrawing.size(drawnScale)
        arrow.contentsScale = pixels
        arrow.bounds.size = size
        arrow.contents = Self.image(size, pixels) { SoftArrowDrawing.draw(in: $0, colors, drawnScale) }
        // It grows and shrinks around its tip, which stays where the click is.
        arrow.anchorPoint = CGPoint(
            x: (room + SoftArrow.tip.x) * drawnScale / size.width, y: (room + SoftArrow.tip.y) * drawnScale / size.height)
        arrow.position = .zero
        let words = labelWords
        labelWords = ""
        drawLabel(words)
    }

    /// Counted from the upper left corner, like this view.
    static func image(_ size: CGSize, _ pixels: Double, _ body: (CGContext) -> Void) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: Int((size.width * pixels).rounded(.up)), height: Int((size.height * pixels).rounded(.up)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: size.height * pixels)
        context.scaleBy(x: pixels, y: -pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        body(context)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}

/// The arrow with its gradient, white edge and soft shadow.
enum SoftArrowDrawing {
    /// Around it, for the shadow.
    static let room = 7.0

    static func size(_ scale: Double) -> CGSize {
        CGSize(width: (SoftArrow.size.width + room * 2) * scale, height: (SoftArrow.size.height + room * 2) * scale)
    }

    /// Into a context that counts from the upper left corner.
    static func draw(in context: CGContext, _ colors: SoftArrow.Colors, _ scale: Double) {
        let path = SoftArrow.path()
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: room, y: room)
        context.saveGState()
        // A shadow ignores the scale, and falls down also where the context is turned around.
        let real = abs(context.userSpaceToDeviceSpaceTransform.d)
        context.setShadow(
            offset: CGSize(width: 0, height: -1.5 * real), blur: 5 * real,
            color: SoftArrow.shadow.cgColor)
        context.addPath(path)
        context.setStrokeColor(SoftArrow.paper.cgColor)
        context.setLineWidth(SoftArrow.edge)
        context.setLineJoin(.round)
        context.setFillColor(SoftArrow.paper.cgColor)
        context.drawPath(using: .fillStroke)
        context.restoreGState()
        context.addPath(path)
        context.clip()
        let shades = [colors.light.cgColor, colors.dark.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: shades, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: SoftArrow.size.width, y: SoftArrow.size.height),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: room, y: room)
        context.addPath(path)
        context.setStrokeColor(SoftArrow.paper.cgColor)
        context.setLineWidth(SoftArrow.edge)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }
}

/// Only its outline in one color, for a mark that is too small for more.
struct SoftArrowShape: Shape {
    nonisolated func path(in area: CGRect) -> Path {
        let scale = min(area.width / SoftArrow.size.width, area.height / SoftArrow.size.height)
        return Path(SoftArrow.path(scale)).offsetBy(dx: area.minX, dy: area.minY)
    }
}

/// The whole arrow in a picture of SwiftUI.
struct SoftArrowPicture: View {
    var scale = 1.0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, _ in
            context.withCGContext {
                SoftArrowDrawing.draw(
                    in: $0, SoftArrow.colors(for: Theme.accent.shade(palette, Side(isDark: scheme == .dark, isStrong: false))),
                    scale)
            }
        }
        .frame(width: SoftArrowDrawing.size(scale).width, height: SoftArrowDrawing.size(scale).height)
        .accessibilityHidden(true)
    }
}
