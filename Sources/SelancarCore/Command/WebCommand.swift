import Foundation

/// What somebody typed after `selancar` in a terminal. It takes a page without a window and writes it out.
public struct WebCommand: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case markdown, text, html, links, screenshot, pdf, extract }

    public enum Asked: Equatable, Sendable {
        case take(WebCommand)
        case help, version
        /// It cannot be understood, and why.
        case wrong(String)
    }

    /// How it ends. Scripts read these numbers, so none ever changes its meaning.
    public enum End: Int32, Sendable {
        case done = 0
        case failed = 1
        /// The command itself is wrong.
        case misused = 2
        case notLoaded = 3
        /// The server said no or not found. What it sent is written out all the same.
        case refused = 4
        case tooLate = 5
        /// The site tests whether a person is there.
        case needsPerson = 6
        /// Selancar warns of the site and did not open it.
        case dangerous = 7
        /// An address or a profile that was not allowed.
        case notAllowed = 8
    }

    public var kind: Kind
    public var url: URL
    /// Nil writes to the terminal, or to the next program.
    public var output: String?
    public var asJSON = false
    public var asCSV = false
    /// A CSS selector of something that has to be in sight first.
    public var waitsFor: String?
    public var seconds = 30.0
    public var isFullPage = false
    public var isWhole = false
    public var size = CGSize(width: 1280, height: 800)
    /// Pages of this Mac and of the network at home.
    public var mayBeLocal = false
    /// With the sign-ins of the person, after a yes in Selancar.
    public var usesMyProfile = false
    public var spec: PullSpec?

    public init(kind: Kind, url: URL) { (self.kind, self.url) = (kind, url) }

    /// - Parameter given: Without the name of the program.
    public static func read(_ given: [String]) -> Asked {
        var words = given.flatMap { word -> [String] in
            guard word.hasPrefix("--"), let mark = word.firstIndex(of: "=") else { return [word] }
            return [String(word[..<mark]), String(word[word.index(after: mark)...])]
        }[...]
        if words.isEmpty || words.contains("--help") || words.contains("-h") || words.first == "help" { return .help }
        if words.first == "--version" { return .version }
        guard let name = words.popFirst(), let kind = Kind(rawValue: name) else {
            return .wrong(say("There is no command “\(given[0])”."))
        }
        var command = WebCommand(kind: kind, url: URL(filePath: "/")), address: String?, spec: String?
        while let word = words.popFirst() {
            func value() -> String? { words.popFirst() }
            switch word {
            case "-o", "--output":
                guard let file = value(), !file.isEmpty else { return .wrong(say("\(word) needs the name of a file.")) }
                command.output = file == "-" ? nil : file
            case "--json": command.asJSON = true
            case "--csv": command.asCSV = true
            case "--full-page": command.isFullPage = true
            case "--whole": command.isWhole = true
            case "--local": command.mayBeLocal = true
            case "--my-profile": command.usesMyProfile = true
            case "--wait-for":
                guard let selector = value(), !selector.isEmpty else { return .wrong(say("\(word) needs a CSS selector.")) }
                command.waitsFor = selector
            case "--spec":
                guard let given = value(), !given.isEmpty else { return .wrong(say("--spec needs what to take, as JSON.")) }
                spec = given
            case "--timeout":
                guard let seconds = value().flatMap(Double.init), (1...600).contains(seconds) else {
                    return .wrong(say("--timeout needs a number of seconds from 1 to 600."))
                }
                command.seconds = seconds
            case "--size":
                let sides = value()?.lowercased().split(separator: "x").compactMap { Int($0) } ?? []
                guard sides.count == 2, sides.allSatisfy({ (200...4000).contains($0) }) else {
                    return .wrong(say("--size needs a width and a height, such as 1280x800."))
                }
                command.size = CGSize(width: sides[0], height: sides[1])
            default:
                guard !word.hasPrefix("-") else { return .wrong(say("There is no option “\(word)”.")) }
                guard address == nil else { return .wrong(say("One address at a time. “\(word)” is one too many.")) }
                address = word
            }
        }
        guard let address else { return .wrong(say("The address of a page is missing.")) }
        guard let url = Self.url(address) else {
            return .wrong(say("“\(address)” is no address of a website. It begins with https:// or http://."))
        }
        command.url = url
        if command.kind == .screenshot || command.kind == .pdf, command.asJSON {
            return .wrong(say("--json is for text, not for pictures and PDFs."))
        }
        if command.asCSV, command.kind != .extract { return .wrong(say("--csv goes with extract.")) }
        if command.kind == .extract {
            guard let spec else { return .wrong(say("extract needs --spec.")) }
            do { command.spec = try PullSpec(spec) } catch { return .wrong(error.words) }
        } else if spec != nil {
            return .wrong(say("--spec goes with extract."))
        }
        return .take(command)
    }

    /// Only websites. Files of this Mac and pages of the browser itself are nobody's business here.
    static func url(_ address: String) -> URL? {
        let hasScheme =
            address.contains("://")
            || address.wholeMatch(of: /(?i)(file|chrome|selancar|javascript|data|about|blob|view-source):.*/) != nil
        guard let url = URL(string: hasScheme ? address : "https://" + address), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil
        else { return nil }
        return url
    }
}
