import Foundation

/// How long a line at the bottom of the page stays. It stands still while the pointer or the keyboard is on it.
///
/// Times are seconds of a clock that only goes forward.
public struct NoticeTime: Equatable, Sendable {
    /// What a line is, and not a number that each place makes up.
    public enum Length: Equatable, Sendable {
        /// Something that is over, with or without a way back.
        case usual
        /// A question or a problem that counts. It can be reached somewhere else too.
        case important
        /// Something that still goes on. Whoever says so also says when it is over.
        case untilOver
    }

    /// Nobody can press what goes the moment the pointer leaves.
    private static let least = 2.0

    /// Nil while nothing ends it but the person, or that what it is about is over.
    private var left: Double?
    /// Nil while it stands still.
    private var since: Double?

    /// - Parameter staysForVoice: Someone who hears the screen needs their own time to get to the button.
    public init(_ length: Length, text: String, hasAction: Bool, staysForVoice: Bool = false, at now: Double) {
        left =
            switch length {
            case .untilOver: nil
            case _ where hasAction && staysForVoice: nil
            case .important: 10
            case .usual: hasAction ? 6 : Self.reading(text)
            }
        since = now
    }

    /// Three seconds, and up to five for a longer sentence.
    private static func reading(_ text: String) -> Double { min(5, max(3, 2 + Double(text.count) / 20)) }

    /// When it goes. Nil while it stays.
    public var end: Double? {
        guard let left, let since else { return nil }
        return since + left
    }

    public mutating func hold(at now: Double) {
        guard let since else { return }
        if let left { self.left = max(0, left - (now - since)) }
        self.since = nil
    }

    public mutating func goOn(at now: Double) {
        guard since == nil else { return }
        if let left { self.left = max(Self.least, left) }
        since = now
    }

    /// The next line of the same kind took the place of this one. It has no new beginning, or something that happens again and
    /// again would keep the line there for good. New words still get the time to be read.
    public func followed(by next: NoticeTime, words: String, areNew: Bool, at now: Double) -> NoticeTime {
        guard let all = next.left, left != nil else {
            var next = next
            if since == nil { next.since = nil }
            return next
        }
        var time = self
        time.hold(at: now)
        time.left = min(all, max(time.left ?? 0, areNew ? Self.reading(words) : 0))
        time.since = since == nil ? nil : now
        return time
    }
}
