import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// AI's arrow over a page, by the layers it is made of.
extension AppTests {
    @Suite struct AgentPointerTests {
        private let view = AgentPointerView()
        private let place = CGPoint(x: 300, y: 200)
        private let target = CGRect(x: 250, y: 188, width: 100, height: 24)

        /// Layers outside of a window drop their animations.
        private let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: false)

        init() {
            view.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
            window.contentView = view
            view.updateLayer()
            view.show(AgentPointing(pointer: CGPoint(x: 700, y: 500), deed: .clicking))
        }

        private var layers: [CALayer] { view.layer?.sublayers ?? [] }
        private var glow: CALayer { layers[0] }
        private var ripple: CALayer { layers[1] }
        private var mover: CALayer { layers[2] }
        private var label: CALayer? { mover.sublayers?.last }

        /// Where the first pixel of the drawn arrow is, counted from the point of the click.
        private func tip() throws -> CGPoint {
            let arrow = try #require(mover.sublayers?.first), size = arrow.bounds.size
            let image = try #require(arrow.contents.map { $0 as! CGImage })
            let picture = NSBitmapImageRep(cgImage: image), pixels = Double(image.width) / size.width
            for step in 0..<image.width + image.height {
                for x in 0...step where x < image.width && step - x < image.height {
                    guard let color = picture.colorAt(x: x, y: step - x), color.alphaComponent > 0.9 else { continue }
                    return CGPoint(
                        x: Double(x) / pixels - arrow.anchorPoint.x * size.width,
                        y: Double(step - x) / pixels - arrow.anchorPoint.y * size.height)
                }
            }
            throw CancellationError()
        }

        @Test func `the tip of the drawing is on the point of the click, also on a small picture`() throws {
            view.show(AgentPointing(pointer: place, target: target, deed: .clicking))
            #expect(mover.position == place)
            let large = try tip()
            #expect(abs(large.x) < 1.5 && abs(large.y) < 1.5)
            view.show(AgentPointing(pointer: place, target: target, deed: .clicking), scale: 0.4)
            #expect(mover.position == CGPoint(x: 120, y: 80))
            #expect(mover.animation(forKey: "way") == nil, "a picture that changes its size takes it along")
            let small = try tip()
            #expect(abs(small.x) < 1.5 && abs(small.y) < 1.5)
            #expect(label?.isHidden == true, "there is no room for words")
        }

        @Test func `it goes on its way in a layer, and a click makes a ripple there`() throws {
            view.show(AgentPointing(pointer: place, target: target, deed: .clicking))
            let way = try #require(mover.animation(forKey: "way"))
            #expect(way.duration <= SoftArrow.longest)
            #expect(ripple.animation(forKey: "ripple") == nil)
            view.show(AgentPointing(pointer: place, target: target, deed: .clicking, clicks: 1))
            #expect(ripple.animation(forKey: "ripple") != nil && ripple.position == place)
            #expect(glow.opacity == 1 && glow.frame.contains(target))
        }

        @Test func `with Reduce Motion it is there at once, without a ripple`() {
            view.isStill = true
            view.show(AgentPointing(pointer: place, target: target, deed: .typing, clicks: 1))
            #expect(mover.position == place && mover.animation(forKey: "way") == nil)
            #expect(ripple.animation(forKey: "ripple") == nil)
        }

        @Test func `its words stay beside the target, and all goes when AI is gone`() throws {
            view.show(AgentPointing(pointer: place, target: target, deed: .asks))
            let label = try #require(label)
            #expect(!label.isHidden)
            #expect(!label.frame.offsetBy(dx: place.x, dy: place.y).intersects(target))
            view.show(AgentPointing())
            #expect(mover.opacity == 0 && glow.opacity == 0)
        }

        @Test func `a page of another size has no light at the old place`() {
            view.show(AgentPointing(pointer: place, target: target, deed: .clicking))
            view.setFrameSize(CGSize(width: 500, height: 600))
            #expect(glow.opacity == 0 && mover.opacity == 1)
        }
    }
}
