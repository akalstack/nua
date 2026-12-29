import AppKit
import PictureMaths
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Films of the sidebar and the panel, beside a page, a new tab and a full chat.
extension AppTests {
    @Suite struct PanelFilmTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
            shell.motion.slowness = Film.slowness
        }

        /// The owner on 2026-12-25: "it has some black or empty space about page since page is instantly resized but the task
        /// still animated". The ground of the window is one loud color here, and is never seen but in the thin gaps.
        @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], ["a page", "a new tab", "a full chat"])
        func `no bare ground is seen while the sidebar or the panel opens and closes`(
            _ look: NSAppearance.Name, _ beside: String
        ) async throws {
            window.appearance = NSAppearance(named: look)
            shell.look.set(.vertical)
            switch beside {
            case "a page": _ = await page("reef")
            case "a new tab": _ = store.openNewTab(from: .keyboard)
            default:
                await pageAndChat()
                shell.showFullChat(from: .keyboard)
            }
            await window.rest()
            let stage = window.stage, loud = NSView(frame: stage.bounds)
            loud.wantsLayer = true
            loud.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1).cgColor
            stage.addSubview(loud)
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(60))
            let covered = try #require(Film.now(of: window)), ground = covered.pictures[0].squares[covered.columns * 50 + 70]
            stage.addSubview(loud, positioned: .below, relativeTo: stage.oldSheet)
            await window.rest()

            // Not the outermost squares: where a thin gap meets the edge of the window, one square is all ground, also at rest.
            let inside = stage.bounds.insetBy(dx: 0, dy: 16)
            func bare(_ film: Film) -> [String] {
                film.pictures.enumerated().compactMap { index, picture in
                    let seen = film.area(in: inside) { Film.difference(picture.squares[$0], ground) < 0.1 }
                    guard seen.count > 0 else { return nil }
                    // Also what was before and after it, because it is mostly a single one.
                    film.pictures[max(0, index - 2)..<min(index + 3, film.pictures.count)].forEach(film.keep)
                    return "\(Int(picture.time * 1000)) ms: \(seen.count) squares in \(seen.frame)"
                }
            }
            let list = { shell.isListOpen ? shell.closeList(from: .pointer) : shell.openList(from: .pointer) }
            let sidebar = { shell.toggleSidebar(from: .pointer) }
            for (name, move) in [("the list", list), ("the sidebar", sidebar)] {
                for way in ["there", "back"] {
                    let film = try await Film.take(of: window, seconds: 0.5) { move() }
                    #expect(film.pictures.count > 12)
                    #expect(bare(film) == [], "\(name), \(way), beside \(beside)")
                    await window.rest()
                }
                let film = try await Film.take(of: window, seconds: 0.7) {
                    for pause in [30, 60, 20, 90, 45, 0] {
                        move()
                        try await Task.sleep(for: .milliseconds(pause) * shell.motion.slowness)
                    }
                }
                #expect(bare(film) == [], "\(name), quickly, beside \(beside)")
                await window.rest()
                try await until("the old picture to go") { stage.oldSheet.isHidden }
            }
        }

        @Test func `the old picture of the page stays until the panel is over it`() async throws {
            let id = await page("reef")
            shell.toggleAssistant(from: .pointer)
            try await until("the old picture") { window.stage.oldSheet.pictured == [id] }
            await window.rest()
            #expect(window.stage.oldSheet.isHidden && window.stage.oldSheet.pictured.isEmpty)
        }

        /// Once in a few hundred times macOS drew the sheet a moment behind, in a picture in which the sidebar was gone already,
        /// and the bare ground of the window was seen for one frame.
        @Test func `what a movement leaves behind goes only after macOS has drawn its end`() async throws {
            _ = await page("reef")
            let sidebar = window.stage.sidebar
            for _ in 1...3 {
                shell.toggleSidebar(from: .pointer)
                try await until("the sidebar to set off") { sidebar.isMovingOnScreen }
                var last = ContinuousClock.now
                while !sidebar.isHidden {
                    if sidebar.isMovingOnScreen { last = .now }
                    try await Task.sleep(for: .milliseconds(1))
                }
                #expect(last.duration(to: .now) > .milliseconds(34), "two frames")
                shell.toggleSidebar(from: .pointer)
                await window.rest()
            }
        }

        /// The owner on 2026-12-29: "clicking tasks still make an animation of the button like it go to right then left". What
        /// stands on a new tab is where it was or where it belongs, and nowhere between or beside. Only the panel slides.
        @Test(arguments: ["the sidebar", "a hidden sidebar", "tabs on top"], [CGFloat(1280), 820])
        func `nothing on a new tab slides when the list or the sidebar comes or goes`(_ sides: String, _ width: CGFloat)
            async throws
        {
            shell.look.set(sides == "tabs on top" ? .horizontal : .vertical)
            window.setContentSize(CGSize(width: width, height: 800))
            _ = store.openNewTab(from: .keyboard)
            if sides == "a hidden sidebar", !shell.look.hidesSidebar { shell.toggleSidebar(from: .keyboard) }
            await window.rest()
            try await until("the tiles") { all(FeaturePictureView.self).count == shell.startShortcuts.count }
            let stage = window.stage
            func places() -> [CGFloat]? {
                guard let whole = stage.layer?.presentation() else { return nil }
                let tiles = all(FeaturePictureView.self).filter { !$0.isHiddenOrHasHiddenAncestor }
                let layers = (tiles as [NSView] + all(LogoLayerView.self)).compactMap { $0.layer?.presentation() }
                return layers.map { whole.convert($0.bounds, from: $0).midX.rounded() } + [
                    stage.input.frameOnScreen.midX.rounded()
                ]
            }
            let tasks: [(String, (ActionOrigin) -> Void)] = [
                ("Tasks opens", { [shell] in $0 == .pointer ? shell.open(.tasks) : shell.openList(from: $0) }),
                ("Tasks closes", { [shell] in shell.closeList(from: $0) }),
                ("the shortcut", { [shell] in shell.openList(from: $0) }),
                ("the button", { [shell] _ in shell.toggleAssistant(from: .pointer) }),
                ("the sidebar", { [shell] in shell.toggleSidebar(from: $0) }),
            ]
            for (name, move) in tasks {
                CATransaction.flush()
                let before = try #require(places())
                let seen = await watch(places) { move(name == "the shortcut" ? .keyboard : .pointer) }
                CATransaction.flush()
                let after = try #require(places())
                #expect(seen.count > 2)
                let wrong = seen.filter { $0 != before && $0 != after }
                #expect(wrong.isEmpty, "\(name) with \(sides): from \(before) to \(after)")
                let firstNew = seen.firstIndex(of: after) ?? 0
                #expect(seen[firstNew...].allSatisfy { $0 == after }, "\(name): never back")
            }
        }
    }
}
