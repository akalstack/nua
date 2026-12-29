import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// The card for several forms: what it asks, how it changes, and what stays in the chat.
struct FormTranscriptTests {
    private static func row(_ tab: String, _ state: FormState, missing: [String] = []) -> FormRow {
        let part = DraftPart(kind: .recipient, label: "To", text: "\(tab)@mail.example", hidden: false, own: false)
        return FormRow(
            tab: tab, site: "\(tab).example", title: tab, state: state, draft: DraftCard(act: .send, parts: [part], gaps: []),
            missing: missing)
    }

    private static func question(_ id: String, _ rows: [FormRow]) -> CoreQuestion {
        CoreQuestion(
            id: id, title: "forms", details: [], site: nil, tab: nil, choices: [.allowOnce, .oneByOne, .dontAllow],
            important: true, kind: .forms(forms: rows), connector: nil, draft: nil)
    }

    private static func request(_ chat: Transcript) -> ChatRequest? {
        if case .request(let request) = chat.entries.last?.content { request } else { nil }
    }

    private static func sent(_ states: FormState...) -> [SentForm] {
        states.enumerated().map { SentForm(tab: "\($0.offset)", site: "a.example", title: "", state: $0.element) }
    }

    private static func chat() -> Transcript {
        var chat = Transcript()
        _ = chat.apply(
            .messageAdded(
                message: CoreMessage(
                    id: "m", author: .ai, parts: [.text(text: "Look")], attachments: [], at: 0, ai: nil, ending: nil)))
        return chat
    }

    @Test func `the first button says how many go, and the card stays the same one when another is ready`() throws {
        var chat = Self.chat()
        _ = chat.apply(
            .question(question: Self.question("q1", [Self.row("a", .ready), Self.row("b", .missing, missing: ["Phone"])])))
        #expect(Self.request(chat)?.options == ["Send 1 ready", "One by One", "Don’t send"])
        let entry = try #require(chat.entries.last?.id)
        _ = chat.apply(.question(question: Self.question("q2", [Self.row("a", .ready), Self.row("b", .ready)])))
        #expect(Self.request(chat)?.options.first == "Send 2 ready")
        #expect(chat.entries.last?.id == entry)
    }

    @Test func `the card becomes the list of what was sent, where it stands`() throws {
        var chat = Self.chat()
        _ = chat.apply(.question(question: Self.question("q", [Self.row("a", .ready), Self.row("b", .ready)])))
        let entry = try #require(chat.entries.last?.id)
        _ = chat.apply(.questionClosed(id: "q"))
        _ = chat.apply(.partAdded(message: "m", part: .forms(id: "f", forms: Self.sent(.sending, .sending))))
        #expect(chat.entries.last?.id == entry)
        _ = chat.apply(.formsChanged(message: "m", id: "f", forms: Self.sent(.sent, .notSent)))
        guard case .forms(let lines) = chat.entries.last?.content else { return #expect(Bool(false), "\(chat.entries)") }
        #expect(lines.map(\.state) == [.sent, .notSent] && chat.entries.last?.id == entry)
        #expect(lines.allSatisfy { $0.draft == nil }, "what stood in them is not kept")
    }

    @Test func `after a crash nothing claims to be on its way`() {
        var chat = Self.chat()
        _ = chat.apply(.partAdded(message: "m", part: .forms(id: "f", forms: Self.sent(.sent, .sending))))
        _ = chat.apply(.ended(message: "m", ending: .stopped))
        for case .forms(let lines) in chat.entries.map(\.content) { #expect(lines.map(\.state) == [.sent, .unclear]) }
    }
}

extension AppTests {
    @Suite struct FormCardTests {
        @Observable final class Page {
            var shown: [String] = []
            var answers: [String] = []
        }

        private static let request: ChatRequest = {
            let long = "a-very-long-name-of-a-site-that-nobody-can-remember.example"
            let draft = SendDraft(
                .send,
                parts: [
                    .init(.recipient, "To", "somebody.with.a.long.name@department.of.a.company.example"),
                    .init(.text, "Message", "See you at six.\nBring wax."),
                    .init(.field, "Bcc", "x@evil.example", isHidden: true),
                ])
            return ChatRequest(
                .forms([
                    FormLine(id: "1", site: long, title: "Contact", state: .ready, draft: draft),
                    FormLine(
                        id: "2", site: "b.example", title: "Contact", state: .missing(["Nomor telepon yang bisa dihubungi"]),
                        draft: draft),
                    FormLine(id: "3", site: "c.example", title: "Contact", state: .asksAlone, draft: draft),
                    FormLine(id: "4", site: "d.example", title: "Contact", state: .failed),
                ]), "1 form is ready", options: ["Send 1 ready", "One by One", "Don’t send"])
        }()

        private func show(_ page: Page, width: CGFloat) -> (NSWindow, NSView) {
            Preferences.useScratch()
            AccessibilityTree.listen()
            let motion = MotionSettings()
            motion.override(.reduced)
            let card = RequestCard(
                request: Self.request,
                actions: CardActions(answer: { page.answers.append($0) }, showPage: { page.shown.append($0) }))
            let host = NSHostingView(
                rootView: card.frame(width: width).frame(maxHeight: .infinity, alignment: .top).stageEnvironment(motion, nil))
            let window = NSWindow(
                contentRect: CGRect(x: 100, y: 100, width: width, height: 900), styleMask: .titled, backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFront(nil)
            return (window, host)
        }

        private func items(_ view: NSView) -> [AccessibilityTree.Item] {
            view.layoutSubtreeIfNeeded()
            return AccessibilityTree(view).items
        }

        private func press(_ name: String, in view: NSView) throws {
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            let selector = #selector(NSView.accessibilityPerformPress)
            let button = try #require(items(view).first { $0.role == "Button" && $0.name.hasPrefix(name) }?.object)
            _ = unsafeBitCast(try #require(button.method(for: selector)), to: Press.self)(button, selector)
        }

        @Test(arguments: [232, 340, 720] as [CGFloat])
        func `four lines with long names stay inside the card`(width: CGFloat) async throws {
            let (window, view) = show(Page(), width: width)
            defer { window.close() }
            try await until("four lines and three answers") { items(view).count { $0.role == "Button" } == 11 }
            for item in items(view) where item.role == "Button" {
                let frame = window.convertFromScreen(item.frame)
                #expect(frame.minX >= 15.5 && frame.maxX <= width - 15.5 && frame.height >= 32, "\(item.name) \(frame)")
            }
        }

        @Test func `a line opens to what stands in the form, says what is hidden, and Fix leads to its page`() async throws {
            let page = Page()
            let (window, view) = show(page, width: 340)
            defer { window.close() }
            try await until("the lines") { items(view).count { $0.role == "Button" } == 11 }
            let heard = items(view).map(\.name)
            #expect(heard.contains { $0.hasPrefix("b.example") && $0.contains("Nomor telepon yang bisa dihubungi is missing") })
            #expect(heard.contains { $0.contains("Sends something the page does not show") })
            #expect(!heard.contains { $0.contains("Bring wax") })
            try press("b.example", in: view)
            try await until("the whole letter") { items(view).contains { $0.name.contains("Bring wax") } }
            try press("Fix on b.example", in: view)
            #expect(page.shown == ["2"] && page.answers.isEmpty)
            try press("Send 1 ready", in: view)
            #expect(page.answers == ["Send 1 ready"])
        }
    }
}
