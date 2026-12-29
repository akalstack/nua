import CoreGraphics
import Testing

@testable import SelancarCore

/// The pointer of AI, wherever it is drawn.
struct SoftArrowTests {
    @Test func `its tip is the outermost point of it`() {
        // The outline with its edge, as it is painted.
        let whole = SoftArrow.path().copy(strokingWithWidth: SoftArrow.edge, lineCap: .round, lineJoin: .round, miterLimit: 1)
            .union(SoftArrow.path())
        let tip = SoftArrow.tip
        #expect(whole.contains(CGPoint(x: tip.x + 0.3, y: tip.y + 0.3)))
        #expect(!whole.contains(CGPoint(x: tip.x - 0.5, y: tip.y - 0.5)))
        #expect(CGRect(origin: .zero, size: SoftArrow.size).insetBy(dx: -0.5, dy: -0.5).contains(whole.boundingBoxOfPath))
    }

    @Test(arguments: [0xFFFFFF, 0x000000, 0x3B82F6, 0xFFD400, 0xE8E8E8, 0x7A1F1F] as [UInt32])
    func `any accent gives an arrow that is seen and words that can be read`(accent: UInt32) {
        let colors = SoftArrow.colors(for: Shade(accent))
        #expect(colors.label.contrast(to: .white) >= 7)
        #expect(colors.dark.contrast(to: .white) >= 7, "on a light page its lower part stands out")
        #expect(colors.light.contrast(to: .black) >= 7, "and on a dark one its tip")
    }

    @Test func `it arrives before AI clicks, and slows down on its way`() {
        let from = CGPoint.zero, far = CGPoint(x: 3000, y: 2000)
        #expect(SoftArrow.seconds(from: from, to: far) <= SoftArrow.longest)
        #expect(SoftArrow.point(from: from, to: far, 0) == from && SoftArrow.point(from: from, to: far, 1) == far)
        #expect(SoftArrow.paced(0) == 0 && SoftArrow.paced(1) == 1)
        let steps = stride(from: 0.0, through: 1, by: 0.05).map(SoftArrow.paced)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(steps[20] - steps[18] < 0.02 && steps[10] > 0.7)
    }

    private let page = CGSize(width: 800, height: 600), words = CGSize(width: 90, height: 20)

    @Test func `its words never cover the target and stay on the page`() {
        for x in stride(from: 0.0, through: 800, by: 40) {
            for y in stride(from: 0.0, through: 600, by: 30) {
                for size in [CGSize(width: 60, height: 24), CGSize(width: 300, height: 180), CGSize(width: 780, height: 40)] {
                    let target = CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
                    guard let place = SoftArrow.label(words, tip: CGPoint(x: x, y: y), target: target, in: page) else { continue }
                    #expect(!place.intersects(target))
                    #expect(CGRect(origin: .zero, size: page).contains(place))
                }
            }
        }
    }

    @Test func `at the right edge its words turn to the other side`() throws {
        let place = try #require(SoftArrow.label(words, tip: CGPoint(x: 780, y: 100), target: nil, in: page))
        #expect(place.maxX < 780)
        #expect(try #require(SoftArrow.label(words, tip: CGPoint(x: 100, y: 100), target: nil, in: page)).minX > 100)
        #expect(SoftArrow.label(words, tip: CGPoint(x: 400, y: 300), target: CGRect(origin: .zero, size: page), in: page) == nil)
    }
}
