import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class CastingEngine: BrowserEngine, CastEngine {
    var castingChanged: ([Casting]) -> Void = { _ in }
    var stopped: [Casting.ID] = []
    func stopCasting(_ id: Casting.ID) { stopped.append(id) }
    /// As the real one says it for a private window.
    var hasCast = true
    var cast: (any CastEngine)? { hasCast ? self : nil }
    func makePage() -> any PageEngine { CastingPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

private final class CastingPage: BlankPage, @MainActor CastPage, @MainActor SheetPage {
    var lists = 0
    var answers: [PageSheet.Answer] = []
    func showCastList() { lists += 1 }
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64) { answers.append(answer) }
}

extension AppTests {
    /// Google Cast, with made-up devices.
    @Suite struct CastTests {
        private let engine = CastingEngine()
        private let shell: ShellModel
        private let window: BrowserWindow
        private let model: PageModel
        private let page: CastingPage

        init() async throws {
            (shell, window) = testWindow(engine: engine)
            shell.store.open(try #require(URL(string: "https://example.com/film")), from: .keyboard)
            await window.rest()
            model = try #require(shell.store.activePage)
            page = try #require(model.engine as? CastingPage)
        }

        private func sheet(_ rest: String) throws -> PageSheet {
            try JSONDecoder().decode(PageSheet.self, from: Data(#"{"kind":"cast","title":"",\#(rest)}"#.utf8)).inOurWords
        }

        @Test func `the command opens the list of the page, and nothing does before`() {
            #expect(page.lists == 0)
            shell.perform(.cast, from: .keyboard)
            #expect(page.lists == 1)
        }

        @Test func `a private window has no casting`() {
            engine.hasCast = false
            #expect(!shell.isAvailable(.cast))
            shell.perform(.cast, from: .keyboard)
            #expect(page.lists == 0)
        }

        @Test func `the list says that it looks, what a device does, and how to end it`() throws {
            let looking = try sheet(#""isBusy":true,"rows":[]"#)
            #expect(SheetCard.detail(looking).contains("Looking for devices") && looking.other == nil)
            let film = try sheet(
                #""casts":"site","rows":[{"title":"Living Room","detail":"","kind":"screen","state":"ready"}]"#)
            #expect(SheetCard.detail(film).contains("by itself") && film.other == "Cast the Whole Tab")
            let tab = try sheet(
                #""casts":"tab","rows":[{"title":"Living Room","detail":"","kind":"screen","state":"casting"}]"#)
            #expect(SheetCard.detail(tab).contains("this tab") && tab.other == "Cast Only the Video")
            #expect(tab.rows.first?.detail == "Click to stop")
            let forbidden = try sheet(#""problem":"networkForbidden","rows":[]"#)
            #expect(SheetCard.detail(forbidden).contains("Local Network") && !SheetCard.detail(forbidden).contains("Looking"))
        }

        @Test func `a profile with a proxy closes the list that a site opens`() async throws {
            try await shell.space.proxy.change(to: ProxyChoice(kind: .socks5, host: "proxy.example", port: 1080), password: nil)
            #expect(!shell.isAvailable(.cast))
            shell.take(.sheet(5, try sheet(#""rows":[]"#)), of: model)
            #expect(page.answers == [.cancel] && model.sheet == nil)
        }

        @Test func `what is cast is on every tab until it ends, and can be stopped there`() async throws {
            let layout = shell.layout(in: CGSize(width: 1200, height: 800))
            #expect(PageTools.castingFrame(in: layout, shell: shell).isEmpty)
            engine.castingChanged([Casting(id: "a", device: "Living Room")])
            shell.store.open(try #require(URL(string: "https://example.com/other")), from: .keyboard)
            await window.rest()
            #expect(!PageTools.castingFrame(in: layout, shell: shell).isEmpty)
            let view = try #require(window.contentView)
            AccessibilityTree.listen()
            func button() -> NSObject? {
                AccessibilityTree(view).items.first { $0.name == "Stop casting to Living Room" }?.object
            }
            _ = await AccessibilityTree.settled(view)
            let stop = try #require(button())
            // As VoiceOver does. It answers with a yes or no, which `perform` would take for an object.
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            let press = #selector(NSView.accessibilityPerformPress)
            _ = unsafeBitCast(try #require(stop.method(for: press)), to: Press.self)(stop, press)
            #expect(engine.stopped == ["a"])
            engine.castingChanged([])
            #expect(PageTools.castingFrame(in: layout, shell: shell).isEmpty)
        }
    }
}
