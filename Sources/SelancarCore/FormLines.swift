import Foundation

/// One of several forms that go out with one yes. What stands in it was read from the page, and nothing in it is a word of AI.
public struct FormLine: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable {
        case ready
        case missing([String])
        /// Buying, signing in and whatever is not understood never go with others.
        case asksAlone
        /// The person is typing in it.
        case inHand
        case failed
        case sending, sent, notSent
        /// Nobody can say whether it went out.
        case unclear
    }

    /// The tab, which has one form at a time.
    public var id: String
    public var site: String
    public var title: String
    public var state: State
    /// Nil once it was sent: what stood in a form is not kept in the chat.
    public var draft: SendDraft?
    /// A part of it could not be read, so the draft may lack something that goes out.
    public var isPartial: Bool

    public init(id: String, site: String, title: String, state: State, draft: SendDraft? = nil, isPartial: Bool = false) {
        (self.id, self.site, self.title, self.state) = (id, site, title, state)
        (self.draft, self.isPartial) = (draft, isPartial)
    }

    public var words: String {
        switch state {
        case .ready: say("Ready")
        case .missing(let fields):
            fields.count == 1 && !fields[0].isEmpty
                ? say("\(fields[0]) is missing") : say(fields.count, "1 field is missing", "\(fields.count) fields are missing")
        case .asksAlone: say("Asks by itself")
        case .inHand: say("You’re using this page")
        case .failed: say("Could not be read")
        case .sending: say("Sending")
        case .sent: say("Sent")
        case .notSent: say("Not sent")
        case .unclear: say("Not clear whether it was sent")
        }
    }

    /// The person can do something about it on its page.
    public var canFix: Bool {
        switch state {
        case .missing, .inHand, .failed: true
        default: false
        }
    }

    /// To whom, about what, or how it begins, in one line. Otherwise the title of the page.
    public var summary: String {
        guard let draft else { return title }
        let kinds: [SendDraft.Kind] = [.recipient, .subject, .text, .field, .when]
        let shown = draft.parts.filter { !$0.isHidden && !$0.text.allSatisfy(\.isWhitespace) }
        guard let kind = kinds.first(where: { kind in shown.contains { $0.kind == kind } }),
            let first = shown.first(where: { $0.kind == kind })
        else { return title }
        return first.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? title
    }

    /// Said on the folded line already, so nobody sends what only the open one shows.
    public var warning: String? {
        guard let draft else { return nil }
        if draft.parts.contains(where: { $0.isHidden }) { return say("Sends something the page does not show") }
        return !isPartial ? nil : say("Not all of it could be read")
    }

    public static func readyCount(_ forms: [FormLine]) -> Int { forms.count { $0.state == .ready } }

    /// Over what became of them.
    public static func outcome(_ forms: [FormLine]) -> String {
        if forms.contains(where: { $0.state == .sending }) {
            return say(forms.count, "Sending 1 form", "Sending \(forms.count) forms")
        }
        let sent = forms.count { $0.state == .sent }
        return sent == forms.count
            ? say(sent, "1 form sent", "All \(sent) forms sent") : say("\(sent) of \(forms.count) forms sent")
    }
}
