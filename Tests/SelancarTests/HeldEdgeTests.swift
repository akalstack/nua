import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// A hand moves the edge of the sidebar, of the panel or between two pages. The pane follows it, the page stands still and
/// is not laid out, and when the hand lets go it changes once.
extension AppTests {
    @Suite struct HeldEdgeTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
        }

        /// What is seen of a page: its width, and where something centred on it is in the window.
        private struct Seen: Equatable, CustomStringConvertible {
            var width: CGFloat
            var middle: CGFloat
            var description: String { "\(width) wide, centred at \(middle)" }
        }

        private func seen(_ host: PageHostView) throws -> Seen {
            let still = try #require(all(StillPage.self, in: host).first)
            let view: NSView
            if !still.isHidden {
                view = try #require(still.subviews.last)
            } else {
                let pages = store.models.values.compactMap(\.page?.engine.view)
                view = try #require(pages.first { $0.isDescendant(of: host) && !$0.isHidden })
            }
            let place = view.convert(view.bounds, to: nil)
            return Seen(width: place.width, middle: place.midX)
        }

        private func all<View: NSView>(_ type: View.Type, in view: NSView? = nil) -> [View] {
            let view = view ?? window.stage
            return (view as? View).map { [$0] } ?? view.subviews.flatMap { all(type, in: $0) }
        }

        private func host(_ tab: TabID) throws -> PageHostView {
            try #require(all(PageHostView.self).first { !$0.isHidden && $0.pane.tab == tab })
        }

        /// The hand goes over these places and lets go. Nothing of the pages changes before that, and once after it.
        private func expectOneChange(
            _ name: String, of tabs: [TabID], _ places: [CGFloat], move: (CGFloat) -> Void, letGo: () -> Void,
            at place: SourceLocation = #_sourceLocation
        ) async throws {
            let hosts = try tabs.map(host)
            let before = try hosts.map(seen)
            let layouts = PageHostView.layoutCount
            for x in places {
                move(x)
                CATransaction.flush()
                let now = try hosts.map(seen)
                #expect(now == before, "\(name) at \(x)", sourceLocation: place)
                try await Task.sleep(for: .milliseconds(8))
            }
            #expect(PageHostView.layoutCount == layouts, "\(name): not laid out under the hand", sourceLocation: place)
            var said = before.map { [$0] }
            func look() throws {
                CATransaction.flush()
                for (index, host) in hosts.enumerated() {
                    let now = try seen(host)
                    if said[index].last != now { said[index].append(now) }
                }
            }
            letGo()
            try look()
            let end = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < end, hosts.contains(where: { $0.isFitting }) {
                try look()
                try await Task.sleep(for: .milliseconds(4))
            }
            await window.rest()
            try look()
            for (index, states) in said.enumerated() {
                #expect(states.count == 2, "\(name), page \(index): \(states)", sourceLocation: place)
            }
            let left = all(StillPage.self).filter { !$0.isHidden }
            #expect(left.isEmpty, "\(name): no picture is left", sourceLocation: place)
        }

        @Test func `the page stands still while the sidebar or the panel is dragged, and changes once`() async throws {
            await pageAndChat()
            let tab = try #require(store.activeID)
            try await expectOneChange(
                "a wider sidebar", of: [tab], [240, 265, 300, 330], move: shell.resizeSidebar, letGo: { shell.finishSidebar() })
            try await expectOneChange(
                "a narrower one", of: [tab], [300, 260, 215, 200], move: shell.resizeSidebar, letGo: { shell.finishSidebar() })
            try await expectOneChange(
                "a wider panel", of: [tab], [400, 430, 470], move: shell.resizePanel, letGo: { shell.finishPanel() })
            try await expectOneChange(
                "a narrower panel", of: [tab], [440, 400, 360], move: shell.resizePanel, letGo: { shell.finishPanel() })
        }

        @Test func `with the sidebar at the right the page stands still too`() async throws {
            shell.look.set(.right)
            await window.rest()
            let tab = await page("reef")
            try await expectOneChange(
                "the sidebar", of: [tab], [260, 300, 330], move: shell.resizeSidebar, letGo: { shell.finishSidebar() })
        }

        @Test func `a step and a double click change the page once`() async throws {
            let tab = await page("reef")
            try await expectOneChange("a step", of: [tab], [], move: { _ in }, letGo: { shell.stepSidebar(by: 40) })
            try await expectOneChange(
                "back to the usual width", of: [tab], [], move: { _ in },
                letGo: { shell.finishSidebar(at: ShellLayout.sidebarWidth) })
        }

        @Test func `pages side by side stand still while the line between them is dragged`() async throws {
            let others = [await page("bay"), await page("cove")]
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            let (divider, line) = try #require(shell.split?.dividers(in: window.stage.pageArea).first)
            try await expectOneChange(
                "the line", of: others, [40, 90, 130].map { line.midX + $0 }, move: { shell.drag(divider, to: $0) },
                letGo: { shell.finishResizing() })
            try await expectOneChange("a double click", of: others, [], move: { _ in }, letGo: { shell.equalize(divider) })
        }

        @Test func `a page that is slow to draw does not keep its old picture`() async throws {
            let tab = await page("reef")
            let engine = try #require(store.models[tab]?.page?.engine as? PaintedPage)
            engine.pause = 20
            let host = try host(tab)
            shell.resizeSidebar(to: 320)
            shell.finishSidebar()
            let still = try #require(all(StillPage.self, in: host).first)
            try await until("its picture") { !still.isHidden }
            let start = ContinuousClock.now
            try await until("the picture to go") { still.isHidden }
            #expect(start.duration(to: .now) < .seconds(2))
            // And the edge goes on at once.
            shell.resizeSidebar(to: 260)
            #expect(window.stage.layout.sidebarWidth == 260)
            engine.pause = nil
            shell.finishSidebar()
        }

        @Test func `Escape brings back the width it had, and nothing was laid out`() async throws {
            _ = await page("reef")
            let width = shell.sides.sidebar
            let edge = try #require(all(SurfaceEdge.self).first { !$0.isHidden })
            let start = edge.convert(CGPoint(x: edge.bounds.midX, y: edge.bounds.midY), to: nil)
            func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: CGPoint(x: x, y: start.y), modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            let layouts = PageHostView.layoutCount
            edge.mouseDown(with: try event(.leftMouseDown, start.x))
            edge.mouseDragged(with: try event(.leftMouseDragged, start.x + 80))
            #expect(shell.sides.sidebar > width)
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
                        keyCode: 53)))
            #expect(shell.sides.sidebar == width)
            edge.mouseDragged(with: try event(.leftMouseDragged, start.x + 120))
            edge.mouseUp(with: try event(.leftMouseUp, start.x + 120))
            await window.rest()
            #expect(shell.sides.sidebar == width && PageHostView.layoutCount == layouts)
        }

        // MARK: Other shapes of the window

        @Test func `with the tabs on top the page stands still while the panel is dragged`() async throws {
            shell.look.set(TabLayout.horizontal)
            await pageAndChat()
            let tab = try #require(store.activeID)
            try await expectOneChange(
                "the panel", of: [tab], [400, 430, 470], move: shell.resizePanel, letGo: { shell.finishPanel() })
        }

        @Test func `with less movement the page stands still and changes once too`() async throws {
            shell.motion.override(.reduced)
            let tab = await page("reef")
            try await expectOneChange(
                "the sidebar", of: [tab], [240, 280, 330], move: shell.resizeSidebar, letGo: { shell.finishSidebar() })
        }

        @Test func `a sidebar that only peeks over the page never lays it out`() async throws {
            let tab = await page("reef")
            shell.toggleSidebar(from: .keyboard)
            await window.rest()
            shell.setPeeking(true, from: .keyboard)
            await window.rest()
            let host = try host(tab), before = try seen(host), layouts = PageHostView.layoutCount
            for width: CGFloat in [240, 280, 330] {
                shell.resizeSidebar(to: width)
                CATransaction.flush()
                #expect(try seen(host) == before, "at \(width)")
                #expect(window.stage.layout.sidebarWidth == width)
            }
            shell.finishSidebar()
            await window.rest()
            #expect(try seen(host) == before && PageHostView.layoutCount == layouts)
        }

        /// Two pages above each other, and the line between them.
        private func stacked() async throws -> (pages: [TabID], line: DividerView) {
            let pages = [await page("bay"), await page("cove")]
            shell.openSideBySide(pages, from: .keyboard)
            await window.rest()
            shell.movePage(.bottom, from: .keyboard)
            await window.rest()
            let line = try #require(all(DividerView.self).first { !$0.isHidden && !$0.divider.isVertical })
            return (pages, line)
        }

        /// How large the page itself is, which its pane may cut off.
        private func size(_ tab: TabID) throws -> CGSize { try #require(store.models[tab]?.page?.engine.view.frame.size) }

        private func hand(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1))
        }

        @Test func `pages above each other keep their size while the line between them is dragged`() async throws {
            let (pages, line) = try await stacked()
            let before = try pages.map(size), layouts = PageHostView.layoutCount
            let start = line.convert(CGPoint(x: line.bounds.midX, y: line.bounds.midY), to: nil)
            line.mouseDown(with: try hand(.leftMouseDown, start))
            for distance in [20.0, 50, 90] {
                line.mouseDragged(with: try hand(.leftMouseDragged, CGPoint(x: start.x, y: start.y - distance)))
                CATransaction.flush()
                #expect(try pages.map(size) == before, "at \(distance)")
            }
            #expect(PageHostView.layoutCount == layouts)
            line.mouseUp(with: try hand(.leftMouseUp, CGPoint(x: start.x, y: start.y - 90)))
            await window.rest()
            let after = try pages.map(size)
            #expect(after.map(\.width) == before.map(\.width))
            #expect(after.map(\.height).sorted() != before.map(\.height).sorted())
            #expect(abs(after[0].height + after[1].height - before[0].height - before[1].height) < 1)
        }

        @Test(arguments: [true, false])
        func `Escape on a line between pages gives them back their room`(isVertical: Bool) async throws {
            let line: DividerView, pages: [TabID]
            if isVertical {
                pages = [await page("bay"), await page("cove")]
                shell.openSideBySide(pages, from: .keyboard)
                await window.rest()
                line = try #require(all(DividerView.self).first { !$0.isHidden && $0.divider.isVertical })
            } else {
                (pages, line) = try await stacked()
            }
            let split = shell.split, before = try pages.map(size), layouts = PageHostView.layoutCount
            let start = line.convert(CGPoint(x: line.bounds.midX, y: line.bounds.midY), to: nil)
            func at(_ distance: CGFloat) -> CGPoint {
                isVertical ? CGPoint(x: start.x + distance, y: start.y) : CGPoint(x: start.x, y: start.y - distance)
            }
            line.mouseDown(with: try hand(.leftMouseDown, start))
            line.mouseDragged(with: try hand(.leftMouseDragged, at(60)))
            #expect(shell.split != split)
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
                        keyCode: 53)))
            #expect(shell.split == split)
            // The hand still holds the button, and moves nothing any more.
            line.mouseDragged(with: try hand(.leftMouseDragged, at(90)))
            line.mouseUp(with: try hand(.leftMouseUp, at(90)))
            await window.rest()
            #expect(shell.split == split && PageHostView.layoutCount == layouts)
            #expect(try pages.map(size) == before)
        }

        @Test func `a centred form of a real page does not move under the hand`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.motion.override(.full)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let engine = try #require(shell.store.models[id]?.page?.engine)
            let actions = try #require(engine as? any PageActions)
            _ = try await actions.run(
                """
                document.body.innerHTML = '<form style="width:320px;height:200px;margin:80px auto;background:#ccc"></form>';
                return '';
                """, [:])
            await window.rest()
            // In the window: where the page is, and where the form is on it.
            func middle() async throws -> CGFloat {
                let place = engine.view.convert(engine.view.bounds, to: nil)
                let form = try await actions.run(
                    "const r = document.querySelector('form').getBoundingClientRect(); return String(r.x + r.width / 2)", [:])
                return place.minX + CGFloat(Double(form ?? "") ?? .nan)
            }
            let start = try await middle()
            for width in [260.0, 300, 340, 250, 210] {
                shell.resizeSidebar(to: width)
                try await Task.sleep(for: .milliseconds(60))
                let now = try await middle()
                #expect(abs(now - start) < 1, "at \(width)")
            }
            shell.resizeSidebar(to: 340)
            shell.finishSidebar()
            // Half of what the page lost on its left, and that is all it moves.
            let end = start + (340 - ShellLayout.sidebarWidth) / 2
            try await until("the form in the middle of what is left") {
                abs(((try? await middle()) ?? 0) - end) < 2
            }
        }
    }
}
