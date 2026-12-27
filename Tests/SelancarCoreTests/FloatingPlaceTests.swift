import CoreGraphics
import Foundation
import Testing

@testable import SelancarCore

@Suite struct FloatingPlaceTests {
    private let screen = CGRect(x: 0, y: 40, width: 1600, height: 900)
    private let page = CGRect(x: 300, y: 120, width: 1000, height: 700)
    private let film = CGSize(width: 1920, height: 1080)

    private func frame(_ place: FloatingPlace, page: CGRect? = nil, covered: [CGRect] = []) -> CGRect {
        place.frame(of: place.size(of: film, on: screen.size), page: page, covered: covered, screen: screen)
    }

    @Test func `it begins in the lower right corner of the page`() {
        #expect(frame(.usual, page: page) == CGRect(x: 900, y: 136, width: 384, height: 216))
    }

    @Test func `it never lies on the input`() {
        let input = CGRect(x: 800, y: 130, width: 480, height: 90)
        let place = frame(.usual, page: page, covered: [input])
        #expect(!place.intersects(input) && page.contains(place))
        #expect(place.maxX == 1284, "it stays on its side")
    }

    @Test func `a window that is away or too small leaves it in the corner of the screen`() {
        let corner = CGRect(x: 1200, y: 56, width: 384, height: 216)
        #expect(frame(.usual) == corner)
        #expect(frame(.usual, page: CGRect(x: 300, y: 120, width: 360, height: 700)) == corner)
    }

    @Test func `every video keeps its proportions and takes as much room`() {
        for video in [
            film, CGSize(width: 1080, height: 1920), CGSize(width: 640, height: 480), CGSize(width: 2560, height: 1080),
        ] {
            let size = FloatingPlace.usual.size(of: video, on: screen.size)
            #expect(abs(size.width / size.height - video.width / video.height) < 0.02)
            #expect(abs(size.width * size.height / (288 * 288) - 1) < 0.02)
        }
    }

    @Test func `near a corner it goes into it, and elsewhere it stays`() {
        var place = FloatingPlace.usual
        let size = place.size(of: film, on: screen.size)
        place.drop(CGRect(origin: CGPoint(x: 340, y: 560), size: size), page: page, screen: screen)
        #expect(place.spot == .page(.topLeft))
        place.drop(CGRect(origin: CGPoint(x: 30, y: 60), size: size), page: page, screen: screen)
        #expect(place.spot == .screen(.bottomLeft))
        let free = CGRect(origin: CGPoint(x: 560, y: 380), size: size)
        place.drop(free, page: page, screen: screen)
        #expect(frame(place, page: page) == free)
    }

    @Test func `a screen that is gone does not take it along`() {
        let place = FloatingPlace(spot: .free(CGPoint(x: 4000, y: -900)), side: 288)
        #expect(screen.contains(frame(place)))
    }

    @Test(arguments: FloatingPlace.Corner.allCases) func `pulling a corner leaves the opposite one where it is`(
        corner: FloatingPlace.Corner
    ) {
        let before = CGRect(x: 600, y: 400, width: 384, height: 216)
        var point = corner.point(of: before)
        point.x += corner.isRight ? 160 : -160
        let after = FloatingPlace.pulled(before, at: corner, to: point, video: film, screen: screen.size)
        #expect(after.size == CGSize(width: 544, height: 306))
        #expect(corner.opposite.point(of: after) == corner.opposite.point(of: before))
    }

    @Test func `it gets neither too small for its buttons nor as large as the screen`() {
        let before = CGRect(x: 600, y: 400, width: 384, height: 216)
        let small = FloatingPlace.pulled(before, at: .topRight, to: CGPoint(x: 601, y: 401), video: film, screen: screen.size)
        #expect(small.height == FloatingPlace.smallest)
        let large = FloatingPlace.pulled(
            before, at: .topRight, to: CGPoint(x: 9000, y: 9000), video: film, screen: screen.size)
        #expect(large.width <= screen.width * FloatingPlace.largest && large.height <= screen.height * FloatingPlace.largest)
    }

    @Test func `its place and size can be kept`() throws {
        var place = FloatingPlace(spot: .free(CGPoint(x: 40, y: 50)), side: 100)
        place.keep(CGSize(width: 640, height: 360))
        #expect(place.side == 480)
        #expect(try JSONDecoder().decode(FloatingPlace.self, from: JSONEncoder().encode(place)) == place)
    }
}
