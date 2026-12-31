import CoreGraphics
import SelancarCore
import Testing

struct MiddlePlaceTests {
    private let area = CGRect(x: 100, y: 50, width: 800, height: 600)
    private let size = CGSize(width: 360, height: 300)

    @Test func `a card stands in the middle while nothing is there`() {
        #expect(ShellLayout.middle(for: size, in: area, beside: [.zero]) == CGRect(x: 320, y: 200, width: 360, height: 300))
    }

    @Test func `it makes only the way it has to for another card`() {
        let other = CGRect(x: 100, y: 50, width: 360, height: 200)
        #expect(ShellLayout.middle(for: size, in: area, beside: [other])?.origin == CGPoint(x: 320, y: 258))
    }

    @Test func `without room beside the other there is no place`() {
        #expect(ShellLayout.middle(for: size, in: area, beside: [area.insetBy(dx: 200, dy: 200)]) == nil)
    }
}
