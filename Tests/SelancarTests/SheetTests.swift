import AppKit
import SelancarEngine
import Testing

@testable import Selancar

private final class SheetBlank: BlankPage, @MainActor SheetPage {
    var answers: [PageSheet.Answer] = []
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64) { answers.append(answer) }
}

extension AppTests {
    /// Signing in with a passkey and the choice of a device.
    @Suite struct SheetTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let page = SheetBlank()
        private let model: PageModel

        init() async throws {
            (shell, window) = testWindow()
            shell.store.open(try #require(URL(string: "https://example.com/in")), from: .keyboard)
            await window.rest()
            model = PageModel(engine: page)
        }

        private func sheet(_ json: String) throws -> PageSheet {
            try JSONDecoder().decode(PageSheet.self, from: Data(json.utf8))
        }

        @Test func `the engine's words are read, also when most are missing`() throws {
            let choice = try sheet(
                #"{"kind":"passkey","title":"Use a passkey","rows":[{"title":"Phone","detail":"","kind":"phone"}],"cancel":"Cancel"}"#
            )
            #expect(choice.rows.first?.kind == .phone && choice.accept == nil)
            let device = try sheet(#"{"kind":"device","title":"Connect","rows":[],"problem":"bluetoothOff"}"#)
            #expect(SheetCard.detail(device).contains("Bluetooth is off"))
        }

        @Test func `an answer to a question that is gone reaches nobody`() throws {
            shell.take(.sheet(1, PageSheet(kind: .device, title: "One")), of: model)
            let old = try #require(model.sheet)
            shell.take(.sheet(2, PageSheet(kind: .device, title: "Two")), of: model)
            shell.answer(old, of: model, .row(0))
            #expect(page.answers.isEmpty)
            shell.take(.sheetClosed(1), of: model)
            #expect(model.sheet?.id == 2, "the end of the old one does not end the new one")
            shell.answer(try #require(model.sheet), of: model, .row(0))
            #expect(page.answers == [.row(0)])
            shell.take(.sheetClosed(2), of: model)
            #expect(model.sheet == nil)
        }

        @Test func `a passkey that stays on this Mac says so`() {
            var shown = PageSheet(kind: .passkey, title: "Create a passkey")
            #expect(!SheetCard.detail(shown).contains("Kept on this Mac"))
            shown.staysHere = true
            #expect(SheetCard.detail(shown).contains("Kept on this Mac"))
        }

        @Test func `the card is there for the page in view, and not while macOS asks`() async throws {
            let shown = try #require(shell.store.activePage)
            var sheet = PageSheet(kind: .passkey, title: "Use a passkey")
            shell.take(.sheet(3, sheet), of: shown)
            await window.rest()
            #expect(shell.passkeysInView.map(\.id) == [3])
            #expect(!PageTools.passkeyFrames(in: window.stage.layout, shell: shell).isEmpty)
            sheet.isElsewhere = true
            shell.take(.sheet(3, sheet), of: shown)
            #expect(shell.passkeysInView.isEmpty && !shown.waitsForPasskey)
        }

        // MARK: A passkey in the middle

        private func ask(_ page: PageModel, id: UInt64 = 7, code: String? = nil) {
            var sheet = PageSheet(kind: .passkey, title: "Passkeys")
            sheet.code = code
            shell.take(.sheet(id, sheet), of: page)
        }

        private func escape() throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        }

        @Test func `a passkey is asked for in the middle of its page, and only that page waits`() async throws {
            let shown = try #require(shell.store.activePage)
            ask(shown, code: "FIDO:/1")
            await window.rest()
            let stage = window.stage, page = stage.layout.page
            let card = try #require(PageTools.passkeyFrames(in: stage.layout, shell: shell).first).frame
            #expect(abs(card.midX - page.midX) < 1 && abs(card.midY - page.midY) < 1)
            #expect(PageTools.frame(in: stage.layout, shell: shell).isEmpty, "nothing is in the corner")
            #expect(stage.layer(at: CGPoint(x: card.midX, y: card.midY)) == .card)
            let beside = CGPoint(x: page.minX + 20, y: page.maxY - 20)
            #expect(stage.layer(at: beside) == .page)
            let hit = try #require(stage.hitTest(stage.superview.map { stage.convert(beside, to: $0) } ?? beside))
            #expect(!hit.isDescendant(of: shown.engine.view), "a click beside the card does not reach the page")
            shell.store.openNewTab(from: .keyboard)
            #expect(shell.passkeysInView.isEmpty && shown.waitsForPasskey, "it belongs to its tab")
        }

        @Test func `side by side it is in the middle of the page that asks`() async throws {
            let first = try #require(shell.store.activeID)
            shell.store.open(try #require(URL(string: "https://example.com/two")), from: .keyboard)
            let second = try #require(shell.store.activeID)
            shell.openSideBySide([first, second], from: .keyboard)
            ask(try #require(shell.store.models[first]?.page))
            await window.rest()
            let page = try #require(window.stage.layout.split?.frames(in: window.stage.layout.page)[first])
            let card = try #require(PageTools.passkeyFrames(in: window.stage.layout, shell: shell).first).frame
            #expect(abs(card.midX - page.midX) < 1 && abs(card.midY - page.midY) < 1)
            #expect(shell.store.models[second]?.page?.waitsForPasskey == false)
        }

        @Test func `a question of the site and a passkey never lie on each other`() async throws {
            let tab = try #require(shell.store.activeID)
            Task { await shell.ask(tab, [.location], "https://example.com") }
            try await until("the question") { shell.question != nil }
            ask(try #require(shell.store.activePage), code: "FIDO:/1")
            for size in [CGSize(width: 1400, height: 900), CGSize(width: 900, height: 560), CGSize(width: 560, height: 420)] {
                let frames = PageTools.frames(in: shell.layout(in: size), shell: shell).filter { !$0.isEmpty }
                #expect(!frames.isEmpty)
                for (index, frame) in frames.enumerated() {
                    #expect(!frames[(index + 1)...].contains { $0.intersects(frame) }, "\(size)")
                }
            }
        }

        @Test func `Escape ends a passkey also while its card does not have the keyboard`() throws {
            let engine = SheetBlank(), asking = PageModel(engine: engine)
            shell.store.models[try #require(shell.store.activeID)]?.page = asking
            ask(asking)
            window.makeFirstResponder(nil)
            window.sendEvent(try escape())
            #expect(engine.answers == [.cancel])
        }

        @Test func `the code for a phone says what to do with it, also for a new passkey and with a key`() {
            var sheet = PageSheet(kind: .passkey, title: "Passkeys")
            sheet.code = "FIDO:/1"
            #expect(sheet.inOurWords.title == "Use a passkey from your phone")
            #expect(
                SheetCard.detail(sheet.inOurWords).contains("Keep Bluetooth on")
                    && !SheetCard.detail(sheet.inOurWords).contains("security key"))
            (sheet.creates, sheet.takesKey, sheet.problem) = (true, true, "bluetoothOff")
            #expect(sheet.inOurWords.title == "Save a passkey on your phone")
            let detail = SheetCard.detail(sheet.inOurWords)
            #expect(detail.contains("security key") && detail.contains("Bluetooth is off"))
        }
    }
}
