import Testing

@testable import SelancarCore

@Suite struct FormLineTests {
    private func line(_ state: FormLine.State, _ parts: [SendDraft.Part]? = nil, isPartial: Bool = false) -> FormLine {
        FormLine(
            id: "1", site: "mail.example", title: "Contact us", state: state, draft: parts.map { SendDraft(.send, parts: $0) },
            isPartial: isPartial)
    }

    @Test func `a folded line says who gets it, and never what the page hides`() {
        #expect(
            line(.ready, [.init(.text, "", "Hello\nyou"), .init(.recipient, "To", "a@mail.example")]).summary == "a@mail.example")
        #expect(
            line(.ready, [.init(.recipient, "Bcc", "b@evil.example", isHidden: true), .init(.text, "", "Hello\nyou")]).summary
                == "Hello")
        #expect(line(.sent).summary == "Contact us")
    }

    @Test func `what only the open line shows is said on the folded one`() {
        let hidden = line(.ready, [.init(.text, "", "Hello"), .init(.field, "Bcc", "b@evil.example", isHidden: true)])
        #expect(hidden.warning == "Sends something the page does not show")
        #expect(line(.ready, [.init(.text, "", "Hello")], isPartial: true).warning == "Not all of it could be read")
        #expect(line(.ready, [.init(.text, "", "Hello")]).warning == nil)
    }

    @Test func `it names the field that is missing, or how many are`() {
        #expect(line(.missing(["Phone"])).words == "Phone is missing")
        #expect(line(.missing(["Phone", "Name"])).words == "2 fields are missing")
        #expect(line(.missing([""])).words == "1 field is missing")
        #expect(line(.missing(["Phone"])).canFix && !line(.ready).canFix)
    }

    @Test func `the heading counts only what was surely sent`() {
        #expect(FormLine.outcome([line(.sent), line(.sent)]) == "All 2 forms sent")
        #expect(FormLine.outcome([line(.sent), line(.unclear), line(.notSent)]) == "1 of 3 forms sent")
        #expect(FormLine.outcome([line(.sent), line(.sending)]) == "Sending 2 forms")
    }
}
