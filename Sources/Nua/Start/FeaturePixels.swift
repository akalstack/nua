import AppKit
import SelancarCore

/// The same pictures for Arcade, on 16 by 16 squares: the same things in the same places and colors, with an edge in
/// place of the shadow. They move from one square to the next.
extension FeaturePictureView {
    private static let square: CGFloat = 3
    private static let edge = Theme.quiet.opacity(0.45)

    /// Rectangles of squares: left, top, width and height.
    private typealias Squares = (Int, Int, Int, Int)

    @discardableResult
    private func fill(_ ink: ThemeColor, _ all: [Squares], in parent: CALayer? = nil) -> CAShapeLayer {
        let path = CGMutablePath()
        for (x, y, width, height) in all {
            path.addRect(
                CGRect(
                    x: CGFloat(x) * Self.square, y: CGFloat(y) * Self.square, width: CGFloat(width) * Self.square,
                    height: CGFloat(height) * Self.square))
        }
        return line(path, width: 0, ink, isFilled: true, in: parent)
    }

    /// Without its four corners.
    private func block(_ ink: ThemeColor, _ x: Int, _ y: Int, _ width: Int, _ height: Int, isRaised: Bool = false) {
        func shape(_ x: Int, _ y: Int) -> [Squares] {
            [(x + 1, y, width - 2, 1), (x, y + 1, width, height - 2), (x + 1, y + height - 1, width - 2, 1)]
        }
        if isRaised { fill(Self.edge, shape(x + 1, y + 1)) }
        fill(ink, shape(x, y))
    }

    private func blink(_ layer: CALayer, from: Double = 0.2, to: Double = 0.65) {
        move(layer, "opacity", [1, 0, 1], at: [0, from, to, 1], inSteps: true)
    }

    private func step(_ layer: CALayer, _ axis: String, _ squares: [Int]) {
        // One time more than there are places, as Core Animation wants it for steps.
        let times = (0...squares.count).map { Double($0) / Double(squares.count) }
        move(
            layer, "transform.translation." + axis, squares.map { Double($0) * Double(Self.square) }, at: times, inSteps: true)
    }

    func drawPixels() {
        let accent = Theme.accent, light = Theme.input, words = Self.words, behind = Self.behind, quiet = Theme.quiet
        switch drawing {
        case .skills:
            block(behind, 5, 1, 10, 12)
            block(light, 2, 3, 11, 11, isRaised: true)
            fill(words, [(5, 12, 5, 1)])
            // The spark is a small one for a moment.
            fill(accent, [(7, 6, 1, 3), (6, 7, 3, 1)])
            blink(fill(accent, [(7, 4, 1, 2), (7, 9, 1, 2), (4, 7, 2, 1), (9, 7, 2, 1), (6, 6, 3, 3)]))
        case .routines:
            fill(behind, [(5, 1, 6, 14), (3, 2, 10, 12), (2, 3, 12, 10), (1, 5, 14, 6)])
            block(light, 5, 5, 6, 6)
            fill(quiet, [(7, 6, 1, 3), (8, 8, 2, 1)])
            // It goes around in quarters.
            let around = CALayer()
            around.frame = canvas.bounds
            canvas.addSublayer(around)
            fill(
                accent,
                [
                    (5, 2, 5, 1), (4, 3, 1, 1), (3, 4, 1, 1), (2, 5, 1, 6), (3, 11, 1, 1), (4, 12, 1, 1), (5, 13, 6, 1),
                    (11, 12, 1, 1), (12, 11, 1, 1), (13, 7, 1, 4), (9, 1, 1, 3), (10, 2, 1, 1),
                ], in: around)
            move(
                around, "transform.rotation.z", [0, .pi / 2, .pi, .pi * 1.5, .pi * 2], at: [0, 0.15, 0.4, 0.65, 0.9, 1],
                inSteps: true)
        case .tasks:
            block(behind, 5, 1, 10, 12)
            block(light, 2, 3, 11, 11, isRaised: true)
            fill(words, [(9, 6, 3, 1), (4, 10, 3, 1), (4, 12, 3, 1), (4, 11, 1, 1), (6, 11, 1, 1), (8, 11, 3, 1)])
            blink(fill(accent, [(3, 6, 1, 1), (4, 7, 1, 1), (5, 6, 1, 1), (6, 5, 1, 1), (7, 4, 1, 1)]))
        case .gallery:
            for (x, ink, side) in [(1, behind, -1), (8, Self.behindToo, 1)] {
                let card = fill(ink, [(x + 1, 4, 5, 1), (x, 5, 7, 7), (x + 1, 12, 5, 1)])
                step(card, "x", [0, side, side, 0])
            }
            block(light, 4, 2, 8, 11, isRaised: true)
            fill(accent, [(9, 4, 2, 2)])
            fill(words, [(6, 8, 1, 1), (5, 9, 3, 1), (9, 9, 1, 1), (5, 10, 6, 1)])
        case .chat:
            block(behind, 5, 1, 10, 8)
            fill(Self.edge, [(4, 13, 1, 2), (5, 13, 1, 1)])
            block(light, 1, 4, 12, 8, isRaised: true)
            fill(light, [(3, 12, 2, 1), (3, 13, 1, 1)])
            for index in 0..<3 {
                let begin = 0.05 + Double(index) * 0.25
                blink(fill(accent, [(3 + index * 3, 7, 2, 2)]), from: begin, to: begin + 0.25)
            }
        case .bookmarks:
            block(behind, 5, 1, 10, 12)
            block(light, 2, 2, 10, 12, isRaised: true)
            fill(words, [(4, 6, 2, 1), (4, 9, 5, 1), (4, 11, 4, 1)])
            fill(accent, [(8, 2, 3, 2)])
            step(fill(accent, [(8, 3, 3, 3), (8, 6, 1, 1), (10, 6, 1, 1)]), "y", [0, 1, 1, 0])
        case .history:
            fill(behind, [(6, 1, 7, 1), (5, 2, 9, 1), (10, 3, 3, 2), (13, 3, 2, 9)])
            fill(Self.edge, [(5, 14, 7, 1), (11, 13, 2, 1), (13, 6, 1, 6), (12, 12, 1, 1)])
            fill(light, [(4, 3, 6, 1), (2, 4, 10, 1), (2, 5, 11, 7), (2, 12, 10, 1), (4, 13, 6, 1), (1, 6, 1, 5)])
            fill(words, [(7, 4, 1, 1), (11, 8, 1, 1), (7, 12, 1, 1), (2, 8, 1, 1)])
            fill(quiet, [(8, 9, 1, 1), (9, 10, 1, 1)])
            fill(accent, [(7, 8, 1, 1)])
            // Around the middle of the clock, and not of the picture.
            let hand = CALayer()
            hand.bounds = CGRect(x: 0, y: 0, width: 21, height: 21)
            hand.position = CGPoint(x: 22.5, y: 25.5)
            canvas.addSublayer(hand)
            fill(accent, [(3, 0, 1, 3)], in: hand)
            move(
                hand, "transform.rotation.z", [0, -.pi / 2, -.pi, -.pi * 1.5, -.pi * 2], at: [0, 0.15, 0.4, 0.65, 0.9, 1],
                inSteps: true)
        case .downloads:
            block(behind, 4, 1, 8, 10)
            let arrow = fill(accent, [(7, 2, 2, 4), (5, 5, 6, 1), (6, 6, 4, 1), (7, 7, 2, 1)])
            block(light, 1, 9, 13, 5, isRaised: true)
            fill(words, [(5, 11, 5, 1)])
            step(arrow, "y", [0, 1, 1, 0])
        case .passwords:
            block(behind, 1, 1, 14, 13)
            let bow = fill(accent, [(6, 2, 4, 1), (5, 3, 1, 4), (10, 3, 1, 4)])
            block(light, 3, 7, 10, 7, isRaised: true)
            fill(quiet, [(7, 9, 2, 2), (7, 11, 1, 1)])
            step(bow, "y", [0, -1, -1, 0])
        case .macros:
            block(behind, 4, 1, 11, 8)
            block(light, 1, 3, 12, 9, isRaised: true)
            fill(words, [(3, 5, 7, 1), (3, 7, 4, 3)])
            let pointer = CALayer()
            pointer.frame = canvas.bounds
            canvas.addSublayer(pointer)
            fill(
                light, [(6, 7, 2, 8), (8, 8, 1, 7), (9, 9, 1, 6), (10, 10, 1, 5), (11, 11, 1, 3), (12, 12, 1, 1)], in: pointer)
            fill(
                accent, [(7, 8, 1, 6), (8, 9, 1, 4), (9, 10, 1, 4), (10, 11, 1, 1), (10, 13, 1, 2), (11, 12, 1, 0)], in: pointer)
            step(pointer, "x", [0, 1, 0, 0])
            step(pointer, "y", [0, 1, 0, 0])
        }
    }
}
