import CoreGraphics
import Foundation

/// Where the window of a floating video stands and how large it is. It belongs to a corner of the page until it is put
/// somewhere else. All places are those of the screen, from the lower left as macOS counts them.
public struct FloatingPlace: Equatable, Codable, Sendable {
    public enum Corner: String, CaseIterable, Codable, Sendable {
        case bottomRight, topRight, bottomLeft, topLeft

        public var isRight: Bool { self == .bottomRight || self == .topRight }
        public var isTop: Bool { self == .topRight || self == .topLeft }
        public var opposite: Corner {
            switch self {
            case .bottomRight: .topLeft
            case .topRight: .bottomLeft
            case .bottomLeft: .topRight
            case .topLeft: .bottomRight
            }
        }

        public func point(of frame: CGRect) -> CGPoint {
            CGPoint(x: isRight ? frame.maxX : frame.minX, y: isTop ? frame.maxY : frame.minY)
        }
    }

    public enum Spot: Equatable, Codable, Sendable {
        /// In the page, and it goes along with the window.
        case page(Corner)
        case screen(Corner)
        /// Its middle.
        case free(CGPoint)
    }

    public var spot: Spot
    /// The side of a square that is as large. So a video for a phone takes as much room as one for a television.
    public var side: CGFloat

    /// 384 × 216 for most videos.
    public static let usual = FloatingPlace(spot: .page(.bottomRight), side: 288)
    /// To the edge of the page or of the screen.
    public static let margin: CGFloat = 16
    /// So near it finds its corner by itself.
    public static let reach: CGFloat = 72
    /// Its shorter side. Everything that has to be on it fits then.
    public static let smallest: CGFloat = 124
    /// Of the screen.
    public static let largest: CGFloat = 0.8

    public init(spot: Spot, side: CGFloat) { (self.spot, self.side) = (spot, side) }

    // MARK: Size

    /// - Parameter video: The video itself. Its proportions are kept, so there is never a bar beside it.
    public func size(of video: CGSize, on screen: CGSize) -> CGSize { Self.size(side, Self.proportion(video), screen) }

    static func proportion(_ video: CGSize) -> CGFloat {
        guard video.width > 0, video.height > 0 else { return 16 / 9 }
        return min(max(video.width / video.height, 0.4), 3)
    }

    private static func size(_ side: CGFloat, _ proportion: CGFloat, _ screen: CGSize) -> CGSize {
        var width = side * proportion.squareRoot()
        width = max(width, proportion >= 1 ? smallest * proportion : smallest)
        width = min(width, screen.width * largest, screen.height * largest * proportion)
        return CGSize(width: width.rounded(), height: (width / proportion).rounded())
    }

    // MARK: Place

    /// - Parameters:
    ///   - page: What is free of the window. Nil when the window cannot be seen.
    ///   - covered: What it must never lie on, such as the input.
    ///   - screen: Without the menu bar and the Dock.
    public func frame(of size: CGSize, page: CGRect?, covered: [CGRect] = [], screen: CGRect) -> CGRect {
        let frame: CGRect
        switch spot {
        case .page(let corner):
            let room = page?.intersection(screen) ?? .null
            guard room.width >= size.width + Self.margin * 2, room.height >= size.height + Self.margin * 2 else {
                return Self.frame(of: size, in: corner, of: screen)
            }
            // The next best corner is the one above or below it.
            let order =
                [corner]
                + Corner.allCases.sorted { ($0.isRight == corner.isRight ? 0 : 1) < ($1.isRight == corner.isRight ? 0 : 1) }
            let places = order.map { Self.frame(of: size, in: $0, of: room) }
            return places.first { place in !covered.contains { $0.intersects(place) } } ?? places[0]
        case .screen(let corner): return Self.frame(of: size, in: corner, of: screen)
        case .free(let middle):
            frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        }
        return Self.inside(screen, frame)
    }

    private static func frame(of size: CGSize, in corner: Corner, of room: CGRect) -> CGRect {
        CGRect(
            x: corner.isRight ? room.maxX - margin - size.width : room.minX + margin,
            y: corner.isTop ? room.maxY - margin - size.height : room.minY + margin, width: size.width, height: size.height)
    }

    /// A screen that is gone, or a smaller one, never leaves it where nobody can reach it.
    static func inside(_ screen: CGRect, _ frame: CGRect) -> CGRect {
        var frame = frame
        frame.origin.x = min(max(frame.minX, screen.minX), max(screen.minX, screen.maxX - frame.width)).rounded()
        frame.origin.y = min(max(frame.minY, screen.minY), max(screen.minY, screen.maxY - frame.height)).rounded()
        return frame
    }

    // MARK: The hand

    /// The hand let go of it here. Near a corner it goes into it, and a corner of the page comes before one of the screen.
    public mutating func drop(_ frame: CGRect, page: CGRect?, screen: CGRect) {
        func corner(of room: CGRect) -> Corner? {
            Corner.allCases.map { corner in
                let there = Self.frame(of: frame.size, in: corner, of: room)
                return (corner, hypot(there.minX - frame.minX, there.minY - frame.minY))
            }
            .filter { $0.1 <= Self.reach }.min { $0.1 < $1.1 }?.0
        }
        let room = page.map { $0.intersection(screen) } ?? .null
        let fits = room.width >= frame.width + Self.margin * 2 && room.height >= frame.height + Self.margin * 2
        spot =
            (fits ? corner(of: room).map(Spot.page) : nil) ?? corner(of: screen).map(Spot.screen)
            ?? .free(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// The hand pulls at a corner. The opposite one stands still, and the proportions stay.
    public static func pulled(_ frame: CGRect, at corner: Corner, to point: CGPoint, video: CGSize, screen: CGSize) -> CGRect {
        let still = corner.opposite.point(of: frame), proportion = proportion(video)
        let width = corner.isRight ? point.x - still.x : still.x - point.x
        let height = corner.isTop ? point.y - still.y : still.y - point.y
        // Whichever way the hand went further.
        let wanted = max(width, height * proportion, 1)
        let size = size(wanted / proportion.squareRoot(), proportion, screen)
        return CGRect(
            x: corner.isRight ? still.x : still.x - size.width, y: corner.isTop ? still.y : still.y - size.height,
            width: size.width, height: size.height)
    }

    public mutating func keep(_ size: CGSize) { side = (size.width * size.height).squareRoot() }
}
