import AppKit
import SwiftUI

/// The two drops of the logo as layers. Core Animation moves them, so motion costs the app nothing.
final class LogoLayerView: SeenView {
    enum Motion: Equatable {
        case still
        /// Plays once: the drops glide together, turn upright, go slightly too far and settle into the S.
        case settle
    }

    private let turn = CALayer()
    private let lower = CAGradientLayer()
    private let upper = CAGradientLayer()
    /// How much it stands out: 0 is flat, 1 as in the icon.
    private(set) var height: CGFloat = 0
    private let raised = [RaisedDrop(isTurned: false), RaisedDrop(isTurned: true)]
    /// Stands out from what is behind it, as in the app's icon. Only while it is large: small, the edges are only noise.
    var isRaised = false { didSet { if isRaised != oldValue { (needsLayout, needsDisplay) = (true, true) } } }
    var motion = Motion.still { didSet { if motion != oldValue { motionChanged() } } }
    var isReduced = false {
        didSet {
            guard isReduced != oldValue else { return }
            stop()
            play()
        }
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for part in [turn, lower, upper] {
            part.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
            part.position = CGPoint(x: 48, y: 48)
        }
        for drop in [lower, upper] {
            drop.mask = CAShapeLayer()
            drop.startPoint = CGPoint(x: 13.0 / 96, y: 20.0 / 96)
            drop.endPoint = CGPoint(x: 60.0 / 96, y: 88.0 / 96)
            drop.locations = [0.1, 1]
        }
        // One drop is the other turned by half a circle, gradient and all.
        upper.transform = CATransform3DMakeRotation(.pi, 0, 0, 1)
        // Both sides lie under both drops, so that no drop has the shadow of the other one on it.
        for part in raised { turn.addSublayer(part.shadow) }
        for part in raised { turn.addSublayer(part.side) }
        turn.addSublayer(lower)
        turn.addSublayer(upper)
        for (part, drop) in zip(raised, [lower, upper]) { drop.addSublayer(part.light) }
        layer?.addSublayer(turn)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (drop, tones, flat) in [(lower, Theme.logoLower, Theme.logoLowerFlat), (upper, Theme.logoUpper, Theme.logoUpperFlat)]
        {
            drop.colors = (isSmall ? [flat, flat] : tones).map { $0.cg(in: self) }
        }
        for (part, tones) in zip(raised, [Theme.logoLower, Theme.logoUpper]) {
            part.color(tones.map { $0.cg(in: self) }, light: Theme.logoLight.cg(in: self))
        }
        CATransaction.commit()
    }

    private var isSmall: Bool { bounds.width < 24 }

    override func setFrameSize(_ size: NSSize) {
        let wasSmall = isSmall
        super.setFrameSize(size)
        if isSmall != wasSmall { needsDisplay = true }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        turn.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width, bounds.height) / 96
        turn.transform = CATransform3DMakeScale(scale, scale, 1)
        for shape in [lower, upper].compactMap({ $0.mask as? CAShapeLayer }) {
            shape.path = isSmall ? Self.smallDrop : Self.drop
            // Drawn on 96 points and then scaled, so a larger logo needs more pixels.
            shape.contentsScale = (window?.backingScaleFactor ?? 2) * max(1, scale)
        }
        // It grows with the logo, so that nothing jumps while setup makes the logo smaller.
        height = isRaised ? min(max((bounds.width - 44) / (96 - 44), 0), 1) : 0
        for part in raised { part.rise(height, pixels: (window?.backingScaleFactor ?? 2) * max(1, scale)) }
        for (drop, part) in zip([lower, upper], raised) { drop.position = CGPoint(x: 48, y: 48 - part.lift) }
        CATransaction.commit()
    }

    // MARK: Motion

    /// It plays once for each time the logo comes into view.
    private var isOwed = false

    override func viewDidMoveToWindow() {
        isOwed = true
        super.viewDidMoveToWindow()
    }

    override func viewDidUnhide() {
        isOwed = true
        super.viewDidUnhide()
    }

    private func stop() {
        for part in [turn, lower, upper] + raised.flatMap { [$0.shadow, $0.side] } { part.removeAllAnimations() }
    }

    /// For tests.
    var isPlaying: Bool { turn.animationKeys()?.isEmpty == false }

    private func motionChanged() {
        isOwed = true
        play()
    }

    override func play() {
        guard isSeen else { return stop() }
        switch motion {
        case .still:
            stop()
        case .settle:
            guard isOwed else { return }
            isOwed = false
            stop()
            isReduced ? appear() : settle()
        }
    }

    private func appear() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fillMode = .backwards
        fade.fromValue = 0
        fade.duration = 0.3
        turn.add(fade, forKey: "appear")
    }

    /// The approved motion, the same numbers as design/logo/animation/selancar-settle.svg.
    private func settle() {
        appear()
        let glide = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
        let rotation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rotation.fillMode = .backwards
        rotation.values = [-42, -42, 4, 0].map { $0 * Double.pi / 180 }
        rotation.keyTimes = [0, 0.12, 0.72, 1]
        rotation.timingFunctions = [glide, glide, glide]
        rotation.duration = 1.8
        turn.add(rotation, forKey: "settle")
        let left = CGPoint(x: -5, y: 5), right = CGPoint(x: 5, y: -5)
        let lowers = [lower, raised[0].side, raised[0].shadow], uppers = [upper, raised[1].side, raised[1].shadow]
        for (drop, distance) in lowers.map({ ($0, left) }) + uppers.map({ ($0, right) }) {
            let position = CABasicAnimation(keyPath: "position")
            position.fillMode = .backwards
            position.fromValue = NSValue(point: CGPoint(x: drop.position.x + distance.x, y: drop.position.y + distance.y))
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fillMode = .backwards
            scale.fromValue = 0.86
            for animation in [position, scale] {
                animation.duration = 1.1
                animation.timingFunction = glide
                drop.add(animation, forKey: animation.keyPath)
            }
        }
    }

    // MARK: Shape

    /// The lower drop on a canvas of 96, from design/logo/final/mark/mark-color.svg.
    nonisolated(unsafe) static let drop = shape(
        from: CGPoint(x: 12.98, y: 19.74), foot: CGPoint(x: 48, y: 93), middle: CGPoint(x: 48, y: 54),
        tip: CGPoint(x: 16.53, y: 21.09), radii: [45, 19.5, 31.5, 2])
    /// The same with a wider gap for less than 24 points, from design/logo/final/small/mark-16.svg.
    nonisolated(unsafe) static let smallDrop = shape(
        from: CGPoint(x: 12.18, y: 20.76), foot: CGPoint(x: 48, y: 93), middle: CGPoint(x: 48, y: 54),
        tip: CGPoint(x: 16.5, y: 22.2), radii: [45, 19.5, 31.5, 2.4])

    nonisolated private static func shape(from start: CGPoint, foot: CGPoint, middle: CGPoint, tip: CGPoint, radii: [CGFloat])
        -> CGPath
    {
        let path = CGMutablePath()
        path.move(to: start)
        arc(path, to: foot, radius: radii[0], increasing: false)
        arc(path, to: middle, radius: radii[1], increasing: false)
        arc(path, to: tip, radius: radii[2], increasing: true)
        arc(path, to: start, radius: radii[3], increasing: false)
        path.closeSubpath()
        return path
    }

    /// The shorter way around a circle, as "A" in SVG draws it.
    nonisolated private static func arc(_ path: CGMutablePath, to end: CGPoint, radius: CGFloat, increasing: Bool) {
        let start = path.currentPoint
        let chord = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        let length = hypot(chord.dx, chord.dy)
        let height = max(0, radius * radius - length * length / 4).squareRoot() * (increasing ? 1 : -1)
        let center = CGPoint(
            x: (start.x + end.x) / 2 - chord.dy / length * height, y: (start.y + end.y) / 2 + chord.dx / length * height)
        path.addArc(
            center: center, radius: radius, startAngle: atan2(start.y - center.y, start.x - center.x),
            endAngle: atan2(end.y - center.y, end.x - center.x), clockwise: !increasing)
    }
}

/// What makes a drop stand out: its side below it, light along its edges and a soft shadow, as macOS draws them in the icon.
private final class RaisedDrop {
    let shadow = CALayer()
    let side = CAGradientLayer()
    let light = CAGradientLayer()
    private let edge = CAShapeLayer()
    /// Half of the drop's thickness, so the logo stays in the middle. The same share of the logo as in the icon.
    private(set) var lift: CGFloat = 0

    init(isTurned: Bool) {
        for part in [shadow, side, light] {
            part.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
            part.position = CGPoint(x: 48, y: 48)
        }
        let shape = CAShapeLayer()
        shape.path = LogoLayerView.drop
        side.mask = shape
        (side.startPoint, side.endPoint) = (CGPoint(x: 13.0 / 96, y: 20.0 / 96), CGPoint(x: 60.0 / 96, y: 88.0 / 96))
        shadow.shadowPath = LogoLayerView.drop
        shadow.shadowOpacity = 0.28
        shadow.shadowRadius = 2.4
        // It falls down also from the drop that is turned by half a circle.
        shadow.shadowOffset = CGSize(width: 0, height: isTurned ? -1.6 : 1.6)
        if isTurned { for part in [shadow, side] { part.transform = CATransform3DMakeRotation(.pi, 0, 0, 1) } }
        light.locations = [0.03, 0.3, 0.62, 0.97]
        edge.path = LogoLayerView.drop
        edge.fillColor = nil
        // The drop cuts off the outer half.
        edge.lineWidth = 1.2
        light.mask = edge
    }

    func rise(_ height: CGFloat, pixels: CGFloat) {
        lift = 0.95 * height
        for part in [shadow, side] { part.position = CGPoint(x: 48, y: 48 + lift) }
        side.mask?.contentsScale = pixels
        edge.contentsScale = pixels
        for part in [shadow, side, light] { part.isHidden = height == 0 }
        for part in [shadow, light] { part.opacity = Float(height) }
    }

    func color(_ tones: [CGColor], light white: CGColor) {
        light.colors = [0.5, 0, 0, 0.6].map { white.copy(alpha: $0) ?? white }
        // In a mask only how solid it is counts.
        edge.strokeColor = white
        guard let tail = tones.first.flatMap(NSColor.init(cgColor:)), let head = tones.last.flatMap(NSColor.init(cgColor:)) else {
            return
        }
        side.colors = [tail, head.blended(withFraction: 0.5, of: tail) ?? tail].map(Self.shaded)
    }

    private static func shaded(_ color: NSColor) -> CGColor {
        guard let color = color.usingColorSpace(.sRGB) else { return color.cgColor }
        return NSColor(
            colorSpace: .sRGB, hue: color.hueComponent, saturation: min(color.saturationComponent * 1.2, 1),
            brightness: color.brightnessComponent * 0.76, alpha: color.alphaComponent
        ).cgColor
    }
}

struct LogoView: NSViewRepresentable {
    var motion: LogoLayerView.Motion = .still
    var isRaised = false
    @Environment(MotionSettings.self) private var settings

    func makeNSView(context: Context) -> LogoLayerView {
        let view = LogoLayerView()
        view.isReduced = settings.effects == .reduced
        view.isRaised = isRaised
        view.motion = motion
        return view
    }

    func updateNSView(_ view: LogoLayerView, context: Context) {
        view.isReduced = settings.effects == .reduced
        view.isRaised = isRaised
        view.motion = motion
    }
}
