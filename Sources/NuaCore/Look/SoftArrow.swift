import CoreGraphics

/// The pointer of AI: its outline, its colors, and the way it takes. Everything that shows it draws this one.
public enum SoftArrow {
    public static let size = CGSize(width: 24, height: 26)
    /// The white edge around it.
    public static let edge = 2.0
    /// The outermost point of it, edge included. It is exactly where a click lands.
    public static let tip = CGPoint(x: 0.6, y: 0.7)

    /// Counted from the upper left corner, as SwiftUI and flipped views have it.
    public static func path(_ scale: Double = 1) -> CGPath {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * scale, y: y * scale) }
        let path = CGMutablePath()
        path.move(to: at(2.6, 1.2))
        path.addCurve(to: at(1.1, 2.7), control1: at(1.6, 0.8), control2: at(0.7, 1.7))
        path.addLine(to: at(8.1, 21.9))
        path.addCurve(to: at(10.4, 21.9), control1: at(8.5, 23), control2: at(10, 23))
        path.addLine(to: at(13, 14.8))
        path.addCurve(to: at(13.7, 14.1), control1: at(13.1, 14.5), control2: at(13.4, 14.2))
        path.addLine(to: at(20.8, 11.5))
        path.addCurve(to: at(20.8, 9.2), control1: at(21.9, 11.1), control2: at(21.9, 9.6))
        path.closeSubpath()
        return path
    }

    // MARK: Colors

    /// Its edge and its words, the same on every page and in every theme, so that it stands out on dark ones too.
    public static let paper = Shade.white
    public static let shadow = Shade(red: 0.03, green: 0.07, blue: 0.16, alpha: 0.4)

    public struct Colors: Equatable, Sendable {
        /// Of its gradient, from the tip on.
        public var light, dark: Shade
        /// Under the white words beside it.
        public var label: Shade
    }

    /// In the hue of the theme, and always as bright as it needs to be for its white edge and words. So it can be seen on
    /// any page in any theme, also where the accent is nearly white or black.
    public static func colors(for accent: Shade) -> Colors {
        let seen = SeenColor(accent)
        return Colors(
            light: seen.shade(luminance: 0.4), dark: seen.shade(luminance: 0.07), label: seen.shade(luminance: 0.04))
    }

    // MARK: The way

    /// Where it bends, so that it does not go straight like a machine.
    public static func bend(from: CGPoint, to: CGPoint) -> CGPoint {
        CGPoint(
            x: (from.x + to.x) / 2 + (to.y - from.y) * 0.16, y: (from.y + to.y) / 2 - (to.x - from.x) * 0.16)
    }

    /// - Parameter part: Of its way, from 0 to 1.
    public static func point(from: CGPoint, to: CGPoint, _ part: Double) -> CGPoint {
        let bend = bend(from: from, to: to), rest = 1 - part
        return CGPoint(
            x: rest * rest * from.x + 2 * rest * part * bend.x + part * part * to.x,
            y: rest * rest * from.y + 2 * rest * part * bend.y + part * part * to.y)
    }

    /// Seconds until AI clicks. It always has arrived by then, so AI never waits for its pointer.
    public static let longest = 0.42

    public static func seconds(from: CGPoint, to: CGPoint) -> Double {
        min(longest, 0.24 + hypot(to.x - from.x, to.y - from.y) * 0.0006)
    }

    /// Off quickly, and slower and slower as it arrives.
    public static let pace = (x1: 0.3, y1: 0.05, x2: 0.15, y2: 1.0)

    /// The same pace for a film, which draws each moment by itself.
    public static func paced(_ time: Double) -> Double {
        guard time > 0 else { return 0 }
        guard time < 1 else { return 1 }
        func value(_ a: Double, _ b: Double, _ t: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        var (low, high) = (0.0, 1.0)
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if value(pace.x1, pace.x2, middle) < time { low = middle } else { high = middle }
        }
        return value(pace.y1, pace.y2, (low + high) / 2)
    }

    // MARK: The words beside it

    /// Where its label goes: beside the arrow, never over what it points at, and always whole on the page. Nil when there is
    /// no such place.
    public static func label(_ size: CGSize, tip: CGPoint, target: CGRect?, in page: CGSize) -> CGRect? {
        let gap = 6.0, edge = 4.0
        let right = tip.x + 20, left = tip.x - 6 - size.width
        guard size.width + edge * 2 <= page.width else { return nil }
        let x = right + size.width + edge <= page.width ? right : max(edge, min(left, page.width - edge - size.width))
        let below = max(tip.y + 21, (target?.maxY).map { $0 + gap } ?? 0)
        if below + size.height + edge <= page.height { return CGRect(origin: CGPoint(x: x, y: below), size: size) }
        let above = min(tip.y - 8, (target?.minY).map { $0 - gap } ?? .infinity) - size.height
        if above >= edge { return CGRect(origin: CGPoint(x: x, y: above), size: size) }
        return nil
    }
}

/// What AI does where it points. Only these few words ever stand beside the pointer, and never one of the page.
public enum PointerDeed: String, CaseIterable, Sendable {
    case clicking, typing, choosing, adding, reading, asks
}
