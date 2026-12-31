import AppKit
import SelancarCore
import SwiftUI

/// The picture of a feature on the new tab, drawn for Nua in parts that Core Animation moves by itself.
///
/// All are made the same way, on 48 by 48 points: a soft shape in the accent color behind, a light card with a small
/// shadow in front, quiet lines, and one thing in the full accent color. That one is what moves. They all reach from 6
/// to 42, so they look equally large and stand on one line. Arcade has the same things in pixels, see
/// `FeaturePixels.swift`.
final class FeaturePictureView: NSView {
    static let side: CGFloat = 48
    /// One movement, there and back in its first look.
    static let duration = 0.5
    /// From wherever it is to its first look, when the pointer leaves early.
    private static let back = 0.16

    enum Drawing: CaseIterable {
        case skills, routines, tasks, gallery, chat, bookmarks, history, downloads, passwords, macros

        init(_ shortcut: StartShortcut) {
            self =
                switch shortcut {
                case .skills, .skill: .skills
                case .routines, .routine: .routines
                case .tasks: .tasks
                case .gallery: .gallery
                case .chat: .chat
                case .bookmarks: .bookmarks
                case .history: .history
                case .downloads: .downloads
                case .passwords: .passwords
                case .macro: .macros
                }
        }
    }

    let drawing: Drawing
    let isInPixels: Bool
    /// The pointer or the keyboard is on it.
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            if isLit { play() } else { settle() }
        }
    }
    var isStill = false { didSet { if isStill, !oldValue { stop() } } }

    let canvas = CALayer()
    private var paints: [(FeaturePictureView) -> Void] = []
    private var moves: [(layer: CALayer, animation: CAKeyframeAnimation)] = []

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    init(_ drawing: Drawing, isInPixels: Bool = false) {
        (self.drawing, self.isInPixels) = (drawing, isInPixels)
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        canvas.bounds = bounds
        layer?.addSublayer(canvas)
        if isInPixels { drawPixels() } else { draw() }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for paint in paints { paint(self) }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = min(bounds.width, bounds.height) / Self.side
        canvas.position = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CATransform3DMakeScale(scale, scale, 1)
        func sharpen(_ layer: CALayer) {
            layer.contentsScale = (window?.backingScaleFactor ?? 2) * max(1, scale)
            layer.sublayers?.forEach(sharpen)
        }
        sharpen(canvas)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
        if window == nil { stop() }
    }

    override func viewDidHide() {
        super.viewDidHide()
        stop()
    }

    // MARK: Moving

    private var mayMove: Bool {
        !isStill && !isHiddenOrHasHiddenAncestor && IdleMotion.isAllowed(in: window)
    }

    /// For tests.
    var isPlaying: Bool { moves.contains { $0.layer.animation(forKey: Self.playing + ($0.animation.keyPath ?? "")) != nil } }
    private static let playing = "play."

    private func play() {
        guard mayMove else { return }
        for (layer, animation) in moves {
            layer.removeAllAnimations()
            layer.add(animation, forKey: Self.playing + (animation.keyPath ?? ""))
        }
    }

    private func settle() {
        guard isPlaying else { return }
        for (layer, animation) in moves {
            guard let path = animation.keyPath, let now = layer.presentation()?.value(forKeyPath: path) else { continue }
            layer.removeAnimation(forKey: Self.playing + path)
            let back = CABasicAnimation(keyPath: path)
            back.fromValue = now
            back.toValue = layer.value(forKeyPath: path)
            back.duration = Self.back
            back.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(back, forKey: "back." + path)
        }
    }

    private func stop() { for (layer, _) in moves { layer.removeAllAnimations() } }

    /// - Parameters:
    ///   - values: They begin and end with what the part looks like at rest.
    ///   - inSteps: From one picture to the next, as pixels do.
    func move(_ layer: CALayer, _ path: String, _ values: [Double], at times: [Double], inSteps: Bool = false) {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.duration = Self.duration
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: $0) }
        if inSteps {
            animation.calculationMode = .discrete
        } else {
            animation.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
        }
        moves.append((layer, animation))
    }

    // MARK: Parts

    /// It turns and moves around its own middle.
    @discardableResult
    private func card(
        _ frame: CGRect, radius: CGFloat, _ ink: ThemeColor, isRaised: Bool = false, in parent: CALayer? = nil
    ) -> CAShapeLayer {
        let card = CAShapeLayer()
        card.frame = frame
        (parent ?? canvas).addSublayer(card)
        paints.append { [unowned card] view in
            // As round as the theme wants it, and what is a circle stays one.
            let half = min(frame.width, frame.height) / 2
            let radius = radius >= half ? half : min(view.liveColors.style.radius(radius), half)
            let path = CGPath(
                roundedRect: CGRect(origin: .zero, size: frame.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
            card.path = path
            card.fillColor = ink.cg(in: view)
            guard isRaised else { return }
            card.strokeColor = Theme.hairline.cg(in: view)
            card.lineWidth = 1
            card.shadowPath = path
            card.shadowColor = Theme.shadow.cg(in: view)
            card.shadowOpacity = 0.14
            card.shadowRadius = 2.5
            card.shadowOffset = CGSize(width: 0, height: 1.5)
        }
        return card
    }

    @discardableResult
    func line(
        _ path: CGPath, width: CGFloat, _ ink: ThemeColor, isFilled: Bool = false, in parent: CALayer? = nil
    ) -> CAShapeLayer {
        let line = CAShapeLayer()
        line.frame = parent?.bounds ?? canvas.bounds
        line.path = path
        line.lineWidth = width
        line.lineCap = .round
        line.lineJoin = .round
        (parent ?? canvas).addSublayer(line)
        paints.append { [unowned line] view in
            // With Increase Contrast nothing steps back.
            let ink = ink == Self.words && DisplayNeeds.shared.increasesContrast ? Theme.quiet : ink
            line.fillColor = isFilled ? ink.cg(in: view) : nil
            line.strokeColor = isFilled ? nil : ink.cg(in: view)
        }
        return line
    }

    private func path(_ points: CGPoint...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }

    static let behind = Theme.accent.opacity(0.18)
    /// Beside the first one, where two lie behind a card.
    static let behindToo = Theme.accent.opacity(0.32)
    static let words = Theme.quiet.opacity(0.5)
    /// Of a quiet line on a card.
    private static let thick: CGFloat = 2.2

    // MARK: Drawings

    private func draw() {
        switch drawing {
        case .skills: drawSkills()
        case .routines: drawRoutines()
        case .tasks: drawTasks()
        case .gallery: drawGallery()
        case .chat: drawChat()
        case .bookmarks: drawBookmarks()
        case .history: drawHistory()
        case .downloads: drawDownloads()
        case .passwords: drawPasswords()
        case .macros: drawMacros()
        }
    }

    private func dot(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ ink: ThemeColor, in parent: CALayer) -> CAShapeLayer {
        line(
            CGPath(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size), transform: nil), width: 0,
            ink, isFilled: true, in: parent)
    }

    /// A card with a spark: something AI can do for you. The spark draws in and lights up again.
    private func drawSkills() {
        let back = card(CGRect(x: 14, y: 6, width: 28, height: 32), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 20))
        let front = card(CGRect(x: 7, y: 8, width: 31, height: 34), radius: 8, Theme.input, isRaised: true)
        let spark = line(Self.spark(CGPoint(x: 15.5, y: 14), 9), width: 0, Theme.accent, isFilled: true, in: front)
        // Around its own middle, and not that of the card.
        spark.anchorPoint = CGPoint(x: 0.5, y: 14 / 34)
        spark.position = CGPoint(x: 15.5, y: 14)
        line(path(CGPoint(x: 10, y: 27.5), CGPoint(x: 21, y: 27.5)), width: Self.thick, Self.words, in: front)
        move(spark, "transform.scale", [1, 0.55, 1], at: [0, 0.4, 1])
    }

    /// Four points, with sides that bend in to the middle.
    private static func spark(_ middle: CGPoint, _ size: CGFloat) -> CGPath {
        let path = CGMutablePath(), waist = size * 0.13
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: middle.x + x, y: middle.y + y) }
        path.move(to: point(0, -size))
        path.addQuadCurve(to: point(size, 0), control: point(waist, -waist))
        path.addQuadCurve(to: point(0, size), control: point(waist, waist))
        path.addQuadCurve(to: point(-size, 0), control: point(-waist, waist))
        path.addQuadCurve(to: point(0, -size), control: point(-waist, -waist))
        path.closeSubpath()
        return path
    }

    /// A clock with one arrow around it, which goes around once.
    private func drawRoutines() {
        card(CGRect(x: 6, y: 6, width: 36, height: 36), radius: 18, Self.behind)
        card(CGRect(x: 13, y: 13, width: 22, height: 22), radius: 11, Theme.input, isRaised: true)
        line(path(CGPoint(x: 24, y: 19), CGPoint(x: 24, y: 24), CGPoint(x: 27.2, y: 25.8)), width: 1.8, Theme.quiet)
        let around = CALayer()
        around.frame = canvas.bounds
        canvas.addSublayer(around)
        let arrow = CGMutablePath(), middle = CGPoint(x: 24, y: 24), radius: CGFloat = 14.6
        func point(_ angle: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
        }
        // From the upper right all the way around, and it ends a little before where it began.
        let start = -CGFloat.pi * 0.17, end = start + .pi * 1.72
        arrow.move(to: point(start))
        arrow.addArc(center: middle, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        let tip = point(end), along = end + .pi / 2 + 0.12
        for side in [along + .pi * 0.78, along - .pi * 0.78] {
            arrow.move(to: tip)
            arrow.addLine(to: CGPoint(x: tip.x + cos(side) * 4.1, y: tip.y + sin(side) * 4.1))
        }
        line(arrow, width: 1.9, Theme.accent, in: around)
        move(around, "transform.rotation.z", [0, .pi * 2], at: [0, 1])
    }

    /// A list with one thing done. Its tick is drawn again.
    private func drawTasks() {
        let back = card(CGRect(x: 14, y: 6, width: 27, height: 33), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 20))
        let front = card(CGRect(x: 7, y: 8, width: 31, height: 34), radius: 8, Theme.input, isRaised: true)
        for y in [CGFloat(10.5), 24.5] {
            let isDone = y < 12, circle = CGRect(x: 5, y: y - 4.5, width: 9, height: 9)
            if isDone {
                line(CGPath(ellipseIn: circle, transform: nil), width: 0, Theme.accent, isFilled: true, in: front)
            } else {
                line(CGPath(ellipseIn: circle.insetBy(dx: 0.8, dy: 0.8), transform: nil), width: 1.6, Self.words, in: front)
            }
            line(path(CGPoint(x: 18.5, y: y), CGPoint(x: isDone ? 25 : 23, y: y)), width: Self.thick, Self.words, in: front)
        }
        let tick = line(
            path(CGPoint(x: 7.4, y: 10.7), CGPoint(x: 9, y: 12.3), CGPoint(x: 11.7, y: 8.9)), width: 1.6, Theme.onAccent,
            in: front)
        move(tick, "strokeEnd", [1, 0, 0, 1], at: [0, 0.2, 0.35, 1])
    }

    /// Three pictures in a hand of cards. They spread a little.
    private func drawGallery() {
        let frame = CGRect(x: 11.5, y: 7.5, width: 25, height: 32)
        for (index, turn) in [-0.2, 0.2].enumerated() {
            let picture = card(frame, radius: 6, index == 0 ? Self.behind : Self.behindToo)
            // Around a point below, as cards in a hand.
            picture.anchorPoint = CGPoint(x: 0.5, y: 1.15)
            picture.position = CGPoint(x: frame.midX, y: frame.minY + frame.height * 1.15)
            picture.setValue(turn, forKeyPath: "transform.rotation.z")
            move(picture, "transform.rotation.z", [turn, turn * 1.75, turn], at: [0, 0.5, 1])
        }
        let front = card(frame, radius: 6, Theme.input, isRaised: true)
        line(
            CGPath(ellipseIn: CGRect(x: 14.5, y: 6, width: 5.6, height: 5.6), transform: nil), width: 0, Theme.accent,
            isFilled: true, in: front)
        let hills = CGMutablePath()
        hills.addLines(between: [
            CGPoint(x: 4, y: 26), CGPoint(x: 9.8, y: 17), CGPoint(x: 13.5, y: 22), CGPoint(x: 16.2, y: 19),
            CGPoint(x: 21, y: 26),
        ])
        hills.closeSubpath()
        line(hills, width: 0, Self.words, isFilled: true, in: front)
    }

    /// Two bubbles. In the front one somebody is about to say something.
    private func drawChat() {
        card(CGRect(x: 15, y: 6, width: 28, height: 22), radius: 9, Self.behind)
        let frame = CGRect(x: 5, y: 14, width: 34, height: 23)
        let tail = CGMutablePath()
        tail.addLines(between: [CGPoint(x: 12, y: 34), CGPoint(x: 11.5, y: 42), CGPoint(x: 20.5, y: 35)])
        tail.closeSubpath()
        // Its edge goes on around the tail, so it is seen on white too.
        line(tail, width: 2, Theme.hairline)
        let front = card(frame, radius: 9, Theme.input, isRaised: true)
        line(tail, width: 0, Theme.input, isFilled: true)
        for index in 0..<3 {
            let one = dot(9.5 + CGFloat(index) * 7.5, 11.5, 4.4, Theme.accent, in: front)
            let begin = 0.1 + Double(index) * 0.18
            move(one, "opacity", [1, 1, 0.15, 1, 1], at: [0, begin, begin + 0.18, begin + 0.4, 1])
        }
    }

    /// A page with a ribbon, which slips a little deeper.
    private func drawBookmarks() {
        let back = card(CGRect(x: 14, y: 6, width: 26, height: 33), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 16))
        let front = card(CGRect(x: 7, y: 7, width: 30, height: 35), radius: 8, Theme.input, isRaised: true)
        for (y, end) in [(CGFloat(20), CGFloat(12)), (26, 22), (31, 18)] {
            line(path(CGPoint(x: 6.5, y: y), CGPoint(x: end, y: y)), width: Self.thick, Self.words, in: front)
        }
        let ribbon = CGMutablePath()
        ribbon.addLines(between: [
            CGPoint(x: 16, y: 0), CGPoint(x: 24, y: 0), CGPoint(x: 24, y: 17), CGPoint(x: 20, y: 13.4), CGPoint(x: 16, y: 17),
        ])
        ribbon.closeSubpath()
        // It comes out of the edge of the page, so nothing of it is seen above.
        let slot = CALayer()
        slot.frame = CGRect(x: 0, y: 0, width: 30, height: 35)
        slot.masksToBounds = true
        front.addSublayer(slot)
        line(path(CGPoint(x: 16, y: 0), CGPoint(x: 24, y: 0)), width: 6, Theme.accent, in: slot).lineCap = .butt
        let moving = line(ribbon, width: 0, Theme.accent, isFilled: true, in: slot)
        move(moving, "transform.translation.y", [0, 2.6, 0], at: [0, 0.45, 1])
    }

    /// A clock whose long hand goes back once.
    private func drawHistory() {
        card(CGRect(x: 11, y: 5.5, width: 32, height: 32), radius: 16, Self.behind)
        let face = card(CGRect(x: 5, y: 8, width: 34, height: 34), radius: 17, Theme.input, isRaised: true)
        for place in [CGPoint(x: 17, y: 5), CGPoint(x: 29, y: 17), CGPoint(x: 17, y: 29), CGPoint(x: 5, y: 17)] {
            _ = dot(place.x, place.y, 2.4, Self.words, in: face)
        }
        line(path(CGPoint(x: 17, y: 17), CGPoint(x: 23, y: 20.5)), width: 2, Theme.quiet, in: face)
        let hand = line(path(CGPoint(x: 17, y: 17), CGPoint(x: 17, y: 8.5)), width: 2, Theme.accent, in: face)
        _ = dot(17, 17, 3.6, Theme.accent, in: face)
        move(hand, "transform.rotation.z", [0, -.pi * 2], at: [0, 1])
    }

    /// An arrow that falls into its tray.
    private func drawDownloads() {
        card(CGRect(x: 10, y: 6, width: 28, height: 30), radius: 7, Self.behind)
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: 24, y: 10))
        arrow.addLine(to: CGPoint(x: 24, y: 23))
        arrow.addLines(between: [CGPoint(x: 18.6, y: 17.8), CGPoint(x: 24, y: 23.2), CGPoint(x: 29.4, y: 17.8)])
        let falling = line(arrow, width: 2.4, Theme.accent)
        let tray = card(CGRect(x: 5, y: 27, width: 38, height: 15), radius: 7, Theme.input, isRaised: true)
        line(path(CGPoint(x: 13, y: 7.5), CGPoint(x: 25, y: 7.5)), width: Self.thick, Self.words, in: tray)
        move(falling, "transform.translation.y", [0, 3.4, 0], at: [0, 0.45, 1])
    }

    /// A lock. Its bow goes up and closes again.
    private func drawPasswords() {
        card(CGRect(x: 6, y: 6, width: 36, height: 36), radius: 18, Self.behind)
        let bow = CGMutablePath()
        bow.move(to: CGPoint(x: 17, y: 26))
        bow.addLine(to: CGPoint(x: 17, y: 16))
        bow.addArc(center: CGPoint(x: 24, y: 16), radius: 7, startAngle: .pi, endAngle: 0, clockwise: false)
        bow.addLine(to: CGPoint(x: 31, y: 26))
        let moving = line(bow, width: 2.8, Theme.accent)
        let body = card(CGRect(x: 10, y: 21, width: 28, height: 21), radius: 6, Theme.input, isRaised: true)
        _ = dot(14, 9, 4.4, Theme.quiet, in: body)
        line(path(CGPoint(x: 14, y: 9), CGPoint(x: 14, y: 14)), width: 2.2, Theme.quiet, in: body)
        move(moving, "transform.translation.y", [0, -3, 0], at: [0, 0.45, 1])
    }

    /// A pointer that presses a button by itself.
    private func drawMacros() {
        let back = card(CGRect(x: 13, y: 6, width: 29, height: 26), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 22))
        let front = card(CGRect(x: 5, y: 9, width: 36, height: 29), radius: 8, Theme.input, isRaised: true)
        line(path(CGPoint(x: 9, y: 8), CGPoint(x: 27, y: 8)), width: Self.thick, Self.words, in: front)
        line(path(CGPoint(x: 10.5, y: 17.5), CGPoint(x: 18, y: 17.5)), width: 8, Self.words, in: front)
        let shape = CGMutablePath()
        shape.addLines(between: [
            CGPoint(x: 23.5, y: 23.5), CGPoint(x: 23.5, y: 40), CGPoint(x: 27.7, y: 36.2), CGPoint(x: 30.6, y: 41.9),
            CGPoint(x: 33.7, y: 40.3), CGPoint(x: 30.9, y: 34.9), CGPoint(x: 36.2, y: 34.5),
        ])
        shape.closeSubpath()
        let pointer = CALayer()
        pointer.frame = canvas.bounds
        canvas.addSublayer(pointer)
        // A thin edge, so it stands apart from the button.
        line(shape, width: 2.4, Theme.input, in: pointer)
        line(shape, width: 0, Theme.accent, isFilled: true, in: pointer)
        move(pointer, "transform.translation.y", [0, 3, 0, 0], at: [0, 0.25, 0.55, 1])
        move(pointer, "transform.translation.x", [0, 3, 0, 0], at: [0, 0.25, 0.55, 1])
    }
}

/// The picture as the theme draws it.
struct FeaturePicture: View {
    let drawing: FeaturePictureView.Drawing
    var side = FeaturePictureView.side
    var isLit = false
    /// Nothing in it moves, whatever is on it. What moves ends at once.
    var isStill = false
    @Environment(\.style) private var style

    var body: some View {
        let isInPixels = style.icons == .pixel
        Picture(drawing: drawing, isInPixels: isInPixels, isLit: isLit, isStill: isStill).id(isInPixels)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    private struct Picture: NSViewRepresentable {
        let drawing: FeaturePictureView.Drawing
        let isInPixels: Bool
        let isLit: Bool
        let isStill: Bool
        @Environment(MotionSettings.self) private var motion

        func makeNSView(context: Context) -> FeaturePictureView { FeaturePictureView(drawing, isInPixels: isInPixels) }

        func updateNSView(_ view: FeaturePictureView, context: Context) {
            view.isStill = isStill || motion.effects != .full
            view.isLit = isLit
        }
    }
}
