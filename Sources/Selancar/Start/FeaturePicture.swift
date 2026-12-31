import AppKit
import SelancarCore
import SwiftUI

/// The picture of a feature on the new tab, drawn for Selancar in parts that Core Animation moves by itself.
///
/// All are made the same way, on 48 by 48 points: a thin symbol in the ink on a tile. The symbol moves once. Arcade has
/// pictures of its own in pixels, see `FeaturePixels.swift`.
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

    private func card(_ frame: CGRect, radius: CGFloat, _ ink: ThemeColor) {
        let card = CAShapeLayer()
        card.frame = frame
        canvas.addSublayer(card)
        paints.append { [unowned card] view in
            // As round as the theme wants it. The line lies inside the tile.
            let area = CGRect(origin: .zero, size: frame.size).insetBy(dx: 0.5, dy: 0.5)
            let radius = min(view.liveColors.style.radius(radius), min(frame.width, frame.height) / 2) - 0.5
            card.path = CGPath(roundedRect: area, cornerWidth: max(0, radius), cornerHeight: max(0, radius), transform: nil)
            card.fillColor = ink.cg(in: view)
            card.strokeColor = Theme.hairline.cg(in: view)
            card.lineWidth = 1
        }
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
            line.fillColor = isFilled ? ink.cg(in: view) : nil
            line.strokeColor = isFilled ? nil : ink.cg(in: view)
        }
        return line
    }

    static let behind = Theme.accent.opacity(0.26)
    static let words = Theme.quiet.opacity(0.5)

    // MARK: Drawing

    /// A thin symbol on a tile, both quiet, so the input stays the first thing to be seen.
    private func draw() {
        card(CGRect(x: 2, y: 2, width: 44, height: 44), radius: Theme.cardRadius, Theme.card)
        let look = NSImage.SymbolConfiguration(pointSize: 17, weight: .light)
        guard let image = NSImage(systemSymbolName: drawing.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look)
        else { return }
        let shape = CALayer(), ink = CALayer()
        ink.frame = CGRect(
            x: (Self.side - image.size.width) / 2, y: (Self.side - image.size.height) / 2, width: image.size.width,
            height: image.size.height)
        shape.frame = ink.bounds
        // Sharp on every screen, also a little larger while it moves.
        shape.contents = image.layerContents(forContentsScale: 4)
        shape.contentsGravity = .resizeAspect
        ink.mask = shape
        canvas.addSublayer(ink)
        paints.append { [unowned ink] view in ink.backgroundColor = Theme.ink.opacity(Theme.presence(0.78)).cg(in: view) }
        move(ink, "transform.scale", [1, 1.1, 1], at: [0, 0.4, 1])
    }
}

extension FeaturePictureView.Drawing {
    fileprivate var symbol: String {
        switch self {
        case .skills: BrowserCommand.showSkills.symbol
        case .routines: BrowserCommand.showRoutines.symbol
        case .tasks: BrowserCommand.showTasks.symbol
        case .gallery: BrowserCommand.showGallery.symbol
        case .chat: "bubble.left"
        case .bookmarks: BrowserCommand.showBookmarks.symbol
        case .history: BrowserCommand.showHistory.symbol
        case .downloads: BrowserCommand.showDownloads.symbol
        case .passwords: "key"
        case .macros: "cursorarrow.rays"
        }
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
