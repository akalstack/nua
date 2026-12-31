import Foundation
import Testing

@testable import SelancarCore

struct MovingInTests {
    private func offer(_ path: String, isReadOnly: Bool = false, installed: [String: String] = [:], isTaken: Bool = false)
        -> MovingIn?
    {
        MovingIn(
            app: URL(filePath: path), home: URL(filePath: "/Users/somebody"), isReadOnly: isReadOnly, version: "0.10.0",
            installed: installed, isTaken: isTaken)
    }

    @Test func `it is offered from the disk image and from Downloads, and nowhere else`() {
        #expect(offer("/Volumes/Nua/Nua.app", isReadOnly: true)?.place == .diskImage)
        #expect(offer("/Users/somebody/Downloads/Nua.app")?.place == .downloads)
        #expect(offer("/Users/somebody/Downloads/new/Nua.app")?.place == .downloads)
        #expect(offer("/Applications/Nua.app") == nil)
        #expect(offer("/Users/somebody/Applications/Nua.app") == nil)
        #expect(offer("/Volumes/Work/Nua.app") == nil, "somebody keeps it on a disk of their own")
        #expect(offer("/Users/somebody/Downloads-old/Nua.app") == nil)
    }

    @Test func `a newer one in Applications stays`() {
        let image = "/Volumes/Nua/Nua.app"
        #expect(offer(image, isReadOnly: true, installed: ["Nua.app": "0.9.2"]) != nil)
        #expect(offer(image, isReadOnly: true, installed: ["Nua.app": "0.10.0"]) != nil)
        #expect(offer(image, isReadOnly: true, installed: ["Nua.app": "0.11.0"]) == nil)
    }

    @Test func `an updated one keeps its old file name, and a new one from the disk image takes its place`() {
        let image = "/Volumes/Nua/Nua.app"
        #expect(offer(image, isReadOnly: true)?.to.path == "/Applications/Nua.app")
        #expect(offer(image, isReadOnly: true, installed: ["Selancar.app": "0.2.0"])?.to.path == "/Applications/Selancar.app")
        #expect(offer(image, isReadOnly: true, installed: ["Selancar.app": "0.11.0"]) == nil)
    }

    @Test func `the app of somebody else with our name is never replaced`() {
        #expect(offer("/Volumes/Nua/Nua.app", isReadOnly: true, isTaken: true)?.to.path == "/Applications/Selancar.app")
    }

    @Test func `dragged beside one with the old file name, it offers to be the only one`() {
        let moving = offer("/Applications/Nua.app", installed: ["Selancar.app": "0.1.2", "Nua.app": "0.10.0"])
        #expect(moving?.place == .beside && moving?.to.path == "/Applications/Selancar.app")
        #expect(offer("/Applications/Nua.app", installed: ["Nua.app": "0.10.0"]) == nil)
        #expect(offer("/Applications/Selancar.app", installed: ["Selancar.app": "0.10.0", "Nua.app": "0.1.2"]) == nil)
    }
}
