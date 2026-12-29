import Foundation
import Testing

@testable import SelancarCore

struct MovingInTests {
    private func offer(_ path: String, isReadOnly: Bool = false, other: String? = nil) -> MovingIn? {
        MovingIn(
            app: URL(filePath: path), home: URL(filePath: "/Users/somebody"), isReadOnly: isReadOnly, version: "0.10.0",
            other: other)
    }

    @Test func `it is offered from the disk image and from Downloads, and nowhere else`() {
        #expect(offer("/Volumes/Selancar/Selancar.app", isReadOnly: true)?.place == .diskImage)
        #expect(offer("/Users/somebody/Downloads/Selancar.app")?.place == .downloads)
        #expect(offer("/Users/somebody/Downloads/new/Selancar.app")?.place == .downloads)
        #expect(offer("/Applications/Selancar.app") == nil)
        #expect(offer("/Users/somebody/Applications/Selancar.app") == nil)
        #expect(offer("/Volumes/Work/Selancar.app") == nil, "somebody keeps it on a disk of their own")
        #expect(offer("/Users/somebody/Downloads-old/Selancar.app") == nil)
    }

    @Test func `a newer one in Applications stays`() {
        let image = "/Volumes/Selancar/Selancar.app"
        #expect(offer(image, isReadOnly: true, other: "0.9.2") != nil)
        #expect(offer(image, isReadOnly: true, other: "0.10.0") != nil)
        #expect(offer(image, isReadOnly: true, other: "0.11.0") == nil)
    }
}
