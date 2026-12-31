import Foundation

/// What somebody typed after `selancar` in a terminal. It takes a page without a window and writes it out.
public struct WebCommand: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case markdown, text, html, links, screenshot, pdf, extract }

    public enum Asked: Equatable, Sendable {
        case take(WebCommand)
        case help, version
        /// For Playwright and Puppeteer. 0 takes any port that is free.
        case serve(port: UInt16)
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
    /// A file with one address in each line, instead of `url`. "-" is what comes from the program before.
    public var list: String?
    /// Between two pages of one site.
    public var pause = 1.0
    public var asksRobots = true

    public init(kind: Kind, url: URL) { (self.kind, self.url) = (kind, url) }

    /// - Parameter given: Without the name of the program.
    public static func read(_ given: [String]) -> Asked {
        var words = given.flatMap { word -> [String] in
            guard word.hasPrefix("--"), let mark = word.firstIndex(of: "=") else { return [word] }
            return [String(word[..<mark]), String(word[word.index(after: mark)...])]
        }[...]
        if words.isEmpty || words.contains("--help") || words.contains("-h") || words.first == "help" { return .help }
        if words.first == "--version" { return .version }
        if words.first == "serve" { return serve(Array(words.dropFirst())) }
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
            case "--list":
                guard let file = value(), !file.isEmpty else { return .wrong(say("\(word) needs the name of a file.")) }
                command.list = file
            case "--pause":
                guard let seconds = value().flatMap(Double.init), (0...600).contains(seconds) else {
                    return .wrong(say("--pause needs a number of seconds from 0 to 600."))
                }
                command.pause = seconds
            case "--no-robots": command.asksRobots = false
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
        if command.list != nil {
            guard address == nil else { return .wrong(say("Give an address or --list, not both.")) }
            guard !command.usesMyProfile else { return .wrong(say("--my-profile takes one page at a time.")) }
        } else {
            guard let address else { return .wrong(say("The address of a page is missing.")) }
            guard let url = Self.url(address) else {
                return .wrong(say("“\(address)” is no address of a website. It begins with https:// or http://."))
            }
            command.url = url
        }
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

    private static func serve(_ words: [String]) -> Asked {
        if words.isEmpty { return .serve(port: 0) }
        guard words.count == 2, words[0] == "--port", let port = UInt16(words[1]), port >= 1024 else {
            return .wrong(say("serve takes only --port, with a number from 1024 to 65535."))
        }
        return .serve(port: port)
    }

    /// The addresses of a list, without what stands twice. Lines that begin with # are remarks.
    public static func addresses(_ text: String) -> (urls: [URL], wrong: [String]) {
        var urls: [URL] = [], wrong: [String] = [], seen: Set<URL> = []
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) })
        where !line.isEmpty && !line.hasPrefix("#") {
            guard let url = url(line) else { wrong.append(line); continue }
            if seen.insert(url).inserted { urls.append(url) }
        }
        return (urls, wrong)
    }

    /// Only websites. Files of this Mac and pages of the browser itself are nobody's business here.
    static func url(_ address: String) -> URL? {
        let hasScheme =
            address.contains("://") || address.lowercased().hasPrefix(OldName.scheme + ":")
            || address.wholeMatch(of: /(?i)(file|chrome|javascript|data|about|blob|view-source):.*/) != nil
        guard let url = URL(string: hasScheme ? address : "https://" + address), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil
        else { return nil }
        return url
    }
}
