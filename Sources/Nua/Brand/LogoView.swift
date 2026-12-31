import AppKit
import SwiftUI

/// Stem and arch of the logo as layers. Core Animation moves them, so motion costs the app nothing.
final class LogoLayerView: SeenView {
    enum Motion: Equatable {
        case still
        /// Plays once: the stem comes up, then the arch comes to it.
        case settle
    }

    private let mark = CALayer()
    private let lower = CAGradientLayer()
    private let upper = CAGradientLayer()
    /// How much it stands out: 0 is flat, 1 as in the icon.
    private(set) var height: CGFloat = 0
    private let raised = [RaisedPart(.stem), RaisedPart(.arch)]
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
        for part in [mark, lower, upper] {
            part.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
            part.position = CGPoint(x: 48, y: 48)
        }
        for (part, shape) in [(lower, LogoShape.stem), (upper, .arch)] {
            part.mask = CAShapeLayer()
            (part.startPoint, part.endPoint) = shape.gradient
            part.locations = [0.1, 1]
        }
        // Both sides lie under both parts, so that no part has the shadow of the other one on it.
        for part in raised { mark.addSublayer(part.shadow) }
        for part in raised { mark.addSublayer(part.side) }
        mark.addSublayer(lower)
        mark.addSublayer(upper)
        for (part, face) in zip(raised, [lower, upper]) { face.addSublayer(part.light) }
        layer?.addSublayer(mark)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (part, tones, flat) in [(lower, Theme.logoLower, Theme.logoLowerFlat), (upper, Theme.logoUpper, Theme.logoUpperFlat)]
        {
            part.colors = (isSmall ? [flat, flat] : tones).map { $0.cg(in: self) }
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
        mark.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width, bounds.height) / 96
        mark.transform = CATransform3DMakeScale(scale, scale, 1)
        for (part, form) in [(lower, LogoShape.stem), (upper, .arch)] {
            guard let shape = part.mask as? CAShapeLayer else { continue }
            shape.path = isSmall ? form.small : form.path
            // Drawn on 96 points and then scaled, so a larger logo needs more pixels.
            shape.contentsScale = (window?.backingScaleFactor ?? 2) * max(1, scale)
        }
        // It grows with the logo, so that nothing jumps while setup makes the logo smaller.
        height = isRaised ? min(max((bounds.width - 44) / (96 - 44), 0), 1) : 0
        for part in raised { part.rise(height, pixels: (window?.backingScaleFactor ?? 2) * max(1, scale)) }
        for (face, part) in zip([lower, upper], raised) { face.position = CGPoint(x: 48, y: 48 - part.lift) }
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
        for part in [mark, lower, upper] + raised.flatMap { [$0.shadow, $0.side] } { part.removeAllAnimations() }
    }

    /// For tests.
    var isPlaying: Bool { [mark, lower, upper].contains { $0.animationKeys()?.isEmpty == false } }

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
        mark.add(fade, forKey: "appear")
    }

    /// The same numbers as design/logo/nua/animation/nua-settle.svg.
    private func settle() {
        let now = mark.convertTime(CACurrentMediaTime(), from: nil)
        for (part, raised, distance, begin, time) in [
            (lower, raised[0], CGPoint(x: 0, y: 8), 0, 0.6), (upper, raised[1], CGPoint(x: 8, y: 0), 0.2, 0.7),
        ] {
            for layer in [part, raised.side, raised.shadow] {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                let position = CABasicAnimation(keyPath: "position")
                position.fromValue = NSValue(
                    point: CGPoint(x: layer.position.x + distance.x, y: layer.position.y + distance.y))
                for animation in [fade, position] {
                    animation.beginTime = now + begin
                    animation.duration = time
                    // Not to be seen before its turn.
                    animation.fillMode = .backwards
                    animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                    layer.add(animation, forKey: animation.keyPath)
                }
            }
        }
    }
}

/// The two parts of the n on a canvas of 96, from design/logo/nua/mark/mark-color.svg.
nonisolated enum LogoShape {
    case stem, arch

    var path: CGPath {
        switch self {
        case .stem: Self.stem(CGRect(x: 8, y: 8, width: 22, height: 80))
        case .arch: Self.arch(CGRect(x: 35.5, y: 8, width: 52.5, height: 80), thick: 22, corner: 5, outer: 40, inner: 20)
        }
    }

    /// The same on whole pixels and with a wider gap for less than 24 points, from design/logo/nua/small/mark-16.svg.
    var small: CGPath {
        switch self {
        case .stem: Self.stem(CGRect(x: 6, y: 6, width: 24, height: 84))
        case .arch: Self.arch(CGRect(x: 42, y: 6, width: 48, height: 84), thick: 24, corner: 6, outer: 42, inner: 18)
        }
    }

    /// From the foot to the top, on a canvas of 1.
    var gradient: (from: CGPoint, to: CGPoint) {
        switch self {
        case .stem: (CGPoint(x: 19.0 / 96, y: 94.0 / 96), CGPoint(x: 19.0 / 96, y: 8.0 / 96))
        case .arch: (CGPoint(x: 83.0 / 96, y: 76.0 / 96), CGPoint(x: 36.0 / 96, y: 8.0 / 96))
        }
    }

    private static func stem(_ box: CGRect) -> CGPath {
        CGPath(roundedRect: box, cornerWidth: box.width / 2, cornerHeight: box.width / 2, transform: nil)
    }

    /// From the corners beside the stem over the curve to the foot, and back on the inside.
    private static func arch(_ box: CGRect, thick: CGFloat, corner: CGFloat, outer: CGFloat, inner: CGFloat) -> CGPath {
        let path = CGMutablePath(), foot = thick / 2
        func arc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ from: CGFloat, _ to: CGFloat) {
            path.addArc(
                center: CGPoint(x: x, y: y), radius: radius, startAngle: from * .pi, endAngle: to * .pi, clockwise: to < from)
        }
        arc(box.minX + corner, box.minY + corner, corner, 1, 1.5)
        arc(box.maxX - outer, box.minY + outer, outer, -0.5, 0)
        arc(box.maxX - foot, box.maxY - foot, foot, 0, 1)
        arc(box.maxX - thick - inner, box.minY + thick + inner, inner, 0, -0.5)
        arc(box.minX + corner, box.minY + thick - corner, corner, 0.5, 1)
        path.closeSubpath()
        return path
    }
}

/// What makes a part stand out: its side below it, light along its edges and a soft shadow, as macOS draws them in the icon.
private final class RaisedPart {
    let shadow = CALayer()
    let side = CAGradientLayer()
    let light = CAGradientLayer()
    private let edge = CAShapeLayer()
    /// Half of the part's thickness, so the logo stays in the middle. The same share of the logo as in the icon.
    private(set) var lift: CGFloat = 0

    init(_ form: LogoShape) {
        for part in [shadow, side, light] {
            part.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
            part.position = CGPoint(x: 48, y: 48)
        }
        let shape = CAShapeLayer()
        shape.path = form.path
        side.mask = shape
        (side.startPoint, side.endPoint) = form.gradient
        shadow.shadowPath = form.path
        shadow.shadowOpacity = 0.28
        shadow.shadowRadius = 2.4
        shadow.shadowOffset = CGSize(width: 0, height: 1.6)
        light.locations = [0.03, 0.3, 0.62, 0.97]
        edge.path = form.path
        edge.fillColor = nil
        // The part cuts off the outer half.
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
        guard let foot = tones.first.flatMap(NSColor.init(cgColor:)), let top = tones.last.flatMap(NSColor.init(cgColor:)) else {
            return
        }
        side.colors = [foot, top.blended(withFraction: 0.5, of: foot) ?? foot].map(Self.shaded)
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
