import Foundation

/// A question of the engine that has steps: signing in with a passkey, the choice of a device, or where to cast. Only the person answers
/// it. AI has no way to.
public struct PageSheet: Equatable, Decodable, Sendable {
    public enum Kind: String, Decodable, Sendable { case passkey, device, cast }
    public enum Field: String, Decodable, Sendable {
        /// The number of a security key.
        case pin
        /// A new one, typed twice.
        case newPin
    }
    public struct Row: Equatable, Decodable, Sendable {
        public enum Kind: String, Decodable, Sendable { case phone, key, mac, passkey, password, device, screen, speaker }
        /// Of a device of Google Cast.
        public enum State: String, Decodable, Sendable { case ready, connecting, casting, stopping, failed }
        public var title: String
        public var detail: String
        public var kind: Kind
        public var isConnected: Bool?
        /// A passkey that is on this Mac.
        public var isOfThisMac: Bool?
        public var state: State?
        public init(title: String, detail: String = "", kind: Kind) {
            (self.title, self.detail, self.kind) = (title, detail, kind)
        }
    }

    public var kind: Kind
    public var title: String
    public var detail: String?
    public var problem: String?
    public var isBusy: Bool?
    /// macOS asks in a window of its own.
    public var isElsewhere: Bool?
    /// The new passkey will be only on this Mac.
    public var staysHere: Bool?
    /// The names of the buttons that are there.
    public var accept: String?
    public var canAccept: Bool?
    public var cancel: String?
    public var other: String?
    public var field: Field?
    /// For the camera of a phone.
    public var code: String?
    /// Beside that code: a new passkey is made, and a security key does as well.
    public var creates: Bool?
    public var takesKey: Bool?
    /// What goes to a device of Google Cast. Nil where the site offers nothing of its own.
    public enum Casts: String, Decodable, Sendable { case site, tab }
    public var casts: Casts?
    public var rows: [Row]

    public init(kind: Kind, title: String, rows: [Row] = []) { (self.kind, self.title, self.rows) = (kind, title, rows) }

    public enum Answer: Equatable {
        case row(Int), accept(Secret), other, cancel
    }
}

/// A page whose engine asks such questions.
public protocol SheetPage: PageEngine {
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64)
}
