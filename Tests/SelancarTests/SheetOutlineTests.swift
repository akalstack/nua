import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// The one thin line around the toolbar and what is below it.
extension AppTests {
    @Suite struct SheetOutlineTests {
        /// A page with one color at the left and one at the right, as many sites with a sidebar.
        private final class TwoColors: NSView {
            let colors: (NSColor, NSColor)
            init(_ colors: (NSColor, NSColor)) {
                self.colors = colors
                super.init(frame: .zero)
                wantsLayer = true
                layer?.backgroundColor = colors.0.cgColor
                let right = CALayer()
                right.backgroundColor = colors.1.cgColor
                right.autoresizingMask = [.layerWidthSizable, .layerHeightSizable, .layerMinXMargin]
                right.frame = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
                layer?.addSublayer(right)
                part = right
            }
            required init?(coder: NSCoder) { fatalError("Not used") }
            private var part: CALayer?
            override func setFrameSize(_ size: NSSize) {
                super.setFrameSize(size)
                part?.frame = CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height)
            }
        }
        private final class TwoColorEngine: BrowserEngine {
            let colors: (NSColor, NSColor)
            init(_ colors: (NSColor, NSColor)) { self.colors = colors }
            func makePage() -> any PageEngine { BlankPage(view: TwoColors(colors)) }
            func clearData(since time: Date?) async {}
            func clearData(ofSite site: String) async {}
        }

        private static let pages: [String: (NSColor, NSColor)] = [
            "dark": (.init(white: 0.04, alpha: 1), .init(white: 0.04, alpha: 1)), "light": (.white, .white),
            "two colors": (.init(white: 0.09, alpha: 1), .init(white: 0.95, alpha: 1)),
        ]

        /// The colors of a column, from the toolbar to the lower end of the sheet, one for each place in `heights`.
        private func column(_ x: CGFloat, _ heights: [CGFloat], in window: NSWindow) throws -> [SIMD3<Double>] {
            let picture = NSBitmapImageRep(cgImage: try #require(Camera.picture(of: window.windowNumber)))
            let scale = CGFloat(picture.pixelsWide) / window.frame.width
            return try heights.map { y in
                let color = try #require(
                    picture.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB), "\(x) \(y)")
                return SIMD3(color.redComponent, color.greenComponent, color.blueComponent)
            }
        }

        private func check(_ window: BrowserWindow, _ what: Comment, at place: SourceLocation = #_sourceLocation) async throws {
            await window.rest()
            let layout = window.stage.layout, sheet = layout.sheet
            let heights = [layout.toolbarBottom - 6, layout.toolbarBottom + 12, sheet.midY, sheet.maxY - 40]
            for (side, x) in [("left", sheet.minX + 0.25), ("right", sheet.maxX - 0.75)] {
                var seen: [SIMD3<Double>] = []
                try await until("the same line everywhere: \(what), \(side)", seconds: 4, sees: { seen }, at: place) {
                    seen = (try? column(x, heights, in: window)) ?? []
                    return seen.count == heights.count
                        && seen.allSatisfy { one in (0..<3).allSatisfy { abs(one[$0] - seen[0][$0]) < 0.015 } }
                }
            }
        }

        @Test(arguments: ["dark", "light", "two colors"], [Appearance.dark, .light])
        func `the line is the same beside the toolbar and beside the page`(_ page: String, _ look: Appearance) async throws {
            let before = NSApp.appearance
            look.apply()
            defer {
                NSApp.appearance = before
                DisplayNeeds.shared.ask(for: [])
            }
            let (shell, window) = testWindow(engine: TwoColorEngine(try #require(Self.pages[page])))
            let first = shell.store.open(try #require(URL(string: "https://surf.example/")), from: .keyboard)
            for tabs in [TabLayout.vertical, .horizontal] {
                shell.look.set(tabs)
                try await check(window, "\(page), \(tabs)")
                DisplayNeeds.shared.ask(for: [.contrast])
                try await check(window, "\(page), \(tabs), more contrast")
                DisplayNeeds.shared.ask(for: [])
            }
            // Clicks and scrolling at the edge are for the page.
            let sheet = window.stage.layout.sheet, view = try #require(shell.store.models[first]?.page?.engine.view)
            for x in [sheet.minX + 0.5, sheet.maxX - 0.5] {
                let hit = window.stage.hitTest(CGPoint(x: x, y: sheet.midY))
                #expect(hit?.isDescendant(of: view) == true, "\(String(describing: hit))")
            }
            window.orderOut(nil)
        }

        @Test(arguments: [Appearance.dark, .light])
        func `side by side each page has one line around it and its bar`(_ look: Appearance) async throws {
            let before = NSApp.appearance
            look.apply()
            defer { NSApp.appearance = before }
            let (shell, window) = testWindow(engine: TwoColorEngine(try #require(Self.pages["two colors"])))
            let pages = try (1...2).map {
                shell.store.open(try #require(URL(string: "https://surf.example/\($0)")), from: .keyboard)
            }
            shell.openSideBySide(pages, from: .keyboard)
            await window.rest()
            let stage = window.stage, frames = try #require(stage.pages.split?.frames(in: stage.pages.area))
            #expect(frames.count == 2)
            for frame in frames.values {
                for x in [frame.minX + 0.25, frame.maxX - 0.75] {
                    // The corners at both ends are round.
                    let seen = try column(x, [frame.minY - 8, frame.minY + 12, frame.midY, frame.maxY - 30], in: window)
                    #expect(seen.allSatisfy { one in (0..<3).allSatisfy { abs(one[$0] - seen[0][$0]) < 0.015 } }, "\(x): \(seen)")
                }
            }
            window.orderOut(nil)
        }

        @Test(arguments: [Appearance.dark, .light])
        func `the line is there around a new tab and a full chat as well`(_ look: Appearance) async throws {
            let before = NSApp.appearance
            look.apply()
            defer { NSApp.appearance = before }
            let (shell, window) = testWindow()
            _ = shell.store.openNewTab(from: .keyboard)
            try await check(window, "a new tab")
            var chat = Chat(question: "Write a surf guide", at: .now)
            chat.apply(.text("The wind comes from the sea."), at: .now)
            chat.finish(at: .now)
            try #require(shell.chats).put(chat)
            shell.openChat(chat.id, here: true, from: .keyboard)
            shell.showFullChat(from: .pointer)
            try await check(window, "a full chat")
            window.orderOut(nil)
        }
    }
}
