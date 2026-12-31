import Foundation

/// Whether a page of AI comes into view by itself, in a task that nobody has to leave a page for. Decided from what AI does
/// and from what the person wrote, never from what the AI says about itself, so it is the same for every AI.
public struct AIPageView: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// Opening, reading, searching, scrolling, following a link, closing a cookie notice.
        case looks
        /// Clicking, typing, choosing or filling in.
        case acts
    }

    /// The person asked to see it, or chose the site a skill opens.
    public private(set) var isAskedFor = false
    /// Once in a task. Whoever goes back to the chat after that is left alone.
    public private(set) var cameIn = false

    public init() {}

    /// - Parameter goesOn: The words join what the task already does, such as an answer to its question.
    public mutating func begins(isAskedFor: Bool, goesOn: Bool) {
        self.isAskedFor = isAskedFor || goesOn && self.isAskedFor
        // New words that ask for it count again.
        if !goesOn || isAskedFor { cameIn = false }
    }

    /// - Parameter isOnTaskPage: A page of this task is in view already, so the view may go on to its next one.
    public func comes(for step: Step, isOnTaskPage: Bool) -> Bool {
        if isOnTaskPage { return true }
        return !cameIn && (step == .acts || isAskedFor)
    }

    public mutating func didCome() { cameIn = true }
}

/// What a request says about pages, in the languages of Selancar. Where it is not clear, the answer is no.
public enum PageWish {
    /// "Open my GitHub issues", "buka halaman pesanan saya".
    public static func asksToSee(_ text: String) -> Bool {
        clauses(of: text).contains { words in
            guard let (verb, rest) = verb(of: words) else { return false }
            switch verb {
            case .opens: return rest.first.map { !afterOpen.contains($0) } ?? false
            case .goes: return !rest.isEmpty
            // "Show me the cheapest flight" wants an answer, "show me the page" wants to see it.
            case .shows: return rest.contains { pages.contains($0) || isAddress($0) }
            case .presses, .turns: return false
            }
        }
    }

    /// "Go to the next page", "open the second result here": it is about the page the person has in front of them.
    public static func isAboutThisPage(_ text: String) -> Bool {
        clauses(of: text).contains { words in
            guard let (verb, rest) = verb(of: words) else { return false }
            switch verb {
            case .presses, .turns: return true
            case .shows: return false
            case .opens, .goes:
                let said = " " + rest.joined(separator: " ") + " "
                return here.contains { said.contains(" \($0) ") }
            }
        }
    }

    private enum Verb { case opens, goes, shows, presses, turns }

    private static let verbs: [([String], Verb)] = [
        (["go", "back"], .turns), (["next", "page"], .turns), (["previous", "page"], .turns),
        (["halaman", "berikutnya"], .turns),
        (["halaman", "selanjutnya"], .turns), (["halaman", "sebelumnya"], .turns), (["kembali"], .turns),
        (["click"], .presses), (["press"], .presses), (["klik"], .presses), (["tekan"], .presses),
        (["go", "to"], .goes), (["take", "me", "to"], .goes), (["visit"], .goes), (["kunjungi"], .goes),
        (["pergi", "ke"], .goes),
        (["bawa", "saya", "ke"], .goes), (["ke"], .goes),
        (["open"], .opens), (["buka"], .opens), (["bukakan"], .opens), (["bring", "up"], .opens), (["pull", "up"], .opens),
        (["show"], .shows), (["let", "me", "see"], .shows), (["tampilkan"], .shows), (["tunjukkan"], .shows),
        (["perlihatkan"], .shows), (["lihatkan"], .shows),
    ]
    /// "Open source editors" and "open issues of last week" open nothing.
    private static let afterOpen: Set<String> = [
        "source", "issues", "questions", "pull", "prs", "tickets", "tasks", "jobs", "positions", "roles", "air", "house",
        "ended", "access", "data", "now", "today",
    ]
    private static let pages: Set<String> = [
        "page", "pages", "site", "website", "tab", "tabs", "webpage", "halaman", "halamannya", "situs", "situsnya", "laman",
    ]
    private static let here = [
        "here", "in this page", "on this page", "in this tab", "on this tab", "on this site", "next page", "previous page",
        "last page", "first page", "di sini", "disini", "di halaman ini", "di tab ini", "di situs ini", "halaman berikutnya",
        "halaman selanjutnya", "halaman sebelumnya", "halaman terakhir", "halaman pertama",
    ]
    private static let joins: Set<String> = ["and", "then", "&", "dan", "lalu", "kemudian", "terus"]
    /// What may stand before the verb of a request.
    private static let before: Set<String> = [
        "please", "can", "could", "would", "will", "you", "now", "first", "just", "also", "i", "want", "to", "ok", "okay", "hey",
        "tolong", "mohon", "coba", "bisa", "bisakah", "kamu", "sekarang", "saya", "aku", "mau", "ingin", "juga",
    ]

    private static func verb(of words: [String]) -> (Verb, [String])? {
        let words = Array(words.drop { before.contains($0) })
        guard let (said, verb) = verbs.first(where: { words.starts(with: $0.0) }) else { return nil }
        return (verb, Array(words.dropFirst(said.count)))
    }

    private static func isAddress(_ word: String) -> Bool {
        if case .address = AddressInput(word) { true } else { false }
    }

    /// The parts of a text that can hold a request of their own, as small words without signs around them.
    private static func clauses(of text: String) -> [[String]] {
        var all: [[String]] = [[]]
        for line in text.lowercased().split(whereSeparator: \.isNewline) {
            all.append([])
            for word in line.split(whereSeparator: \.isWhitespace) {
                let bare = word.trimmingCharacters(in: .punctuationCharacters)
                if joins.contains(String(word)) {
                    all.append([])
                    continue
                }
                if !bare.isEmpty { all[all.count - 1].append(bare) }
                if let last = word.last, ".,;:!?".contains(last) { all.append([]) }
            }
        }
        return all.filter { !$0.isEmpty }
    }
}

/// The words on the buttons of a cookie notice. Pressing one changes nothing that somebody would want to watch.
public enum CookieNotice {
    private static let answers: Set<String> = [
        "accept", "accept all", "accept all cookies", "accept cookies", "allow all", "allow all cookies", "reject all",
        "reject all cookies", "decline", "decline all", "only necessary", "necessary only", "essential only", "got it",
        "terima semua", "terima semua cookie", "terima cookie", "izinkan semua cookie", "tolak semua", "tolak semua cookie",
        "hanya yang diperlukan",
    ]

    /// - Parameter context: What stands around the button. "Accept" alone can be anything.
    public static func isAnswer(_ label: String, in context: String) -> Bool {
        answers.contains(label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)))
            && (label + " " + context).localizedCaseInsensitiveContains("cookie")
    }
}
