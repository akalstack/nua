import Foundation
import SelancarCore
import SelancarEngine

/// Many pages in one go: a few sites at once, one page of a site at a time with a pause after it, and nothing that the site
/// asks programs to leave alone.
final class ListTaker {
    private let command: WebCommand
    private let engine: any BrowserEngine
    private let terminal: CommandLineMode.Terminal
    /// By site, in the order of the list.
    private var waiting: [(site: String, pages: [(number: Int, url: URL)])] = []
    private var worst = WebCommand.End.done
    private let count: Int

    static let together = 4

    init(_ command: WebCommand, _ urls: [URL], on engine: any BrowserEngine, _ terminal: CommandLineMode.Terminal) {
        (self.command, self.engine, self.terminal, count) = (command, engine, terminal, urls.count)
        for (number, url) in urls.enumerated() {
            let site = url.siteName
            if let place = waiting.firstIndex(where: { $0.site == site }) {
                waiting[place].pages.append((number, url))
            } else {
                waiting.append((site, [(number, url)]))
            }
        }
    }

    /// - Returns: How the first page ended that did not go well.
    func take() async -> WebCommand.End {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.together { group.addTask { await self.work() } }
        }
        return worst
    }

    private func work() async {
        while !waiting.isEmpty {
            let site = waiting.removeFirst()
            var rules: [String: RobotsRules?] = [:]
            for (place, page) in site.pages.enumerated() {
                if place > 0 {
                    let wanted = max(command.pause, rules.values.compactMap { $0?.pause }.max() ?? 0)
                    try? await Task.sleep(for: .seconds(wanted))
                }
                await take(page.url, page.number, &rules)
            }
        }
    }

    private func take(_ url: URL, _ number: Int, _ known: inout [String: RobotsRules?]) async {
        var one = command
        one.url = url
        var taken = PageTaker.Taken()
        do throws(PageTaker.Failure) {
            if command.asksRobots {
                let place = "\(url.scheme ?? "")://\(url.host() ?? ""):\(url.port ?? 0)"
                let rules: RobotsRules?
                if let old = known[place] {
                    rules = old
                } else {
                    rules = await Self.robots(of: url, mayBeLocal: command.mayBeLocal)
                    known[place] = .some(rules)
                }
                // Without an answer nobody knows what the site wants.
                guard rules?.allows(url) != false else {
                    throw PageTaker.Failure(
                        end: .notAllowed, words: say("The site asks programs to leave this page alone, in its robots.txt."))
                }
            }
            let taker = PageTaker(one, on: engine)
            defer { taker.close() }
            taken = try await taker.take()
        } catch {
            taken.end = error.end
            taken.notes = [error.words]
        }
        if taken.end != .done, worst == .done { worst = taken.end }
        give(taken, url, number)
    }

    private func give(_ taken: PageTaker.Taken, _ url: URL, _ number: Int) {
        for note in taken.notes { terminal.tell("\(url.absoluteString): \(note)") }
        guard let folder = command.output else {
            struct Line: Encodable {
                let url: String, end: Int32, text: String?, note: String?
            }
            let line = Line(
                url: url.absoluteString, end: taken.end.rawValue,
                text: taken.data.isEmpty ? nil : String(decoding: taken.data, as: UTF8.self), note: taken.notes.first)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
            if let data = try? encoder.encode(line) { try? terminal.write(data + [10]) }
            return
        }
        guard !taken.data.isEmpty else { return }
        let file = URL(filePath: folder).appending(path: Self.name(url, number, of: count) + "." + Self.ending(of: command))
        do { try taken.data.write(to: file, options: .atomic) } catch {
            terminal.tell(error.localizedDescription)
            if worst == .done { worst = .failed }
        }
    }

    /// Such as "007-example.com-a-page", which no address can lead out of its folder.
    static func name(_ url: URL, _ number: Int, of count: Int) -> String {
        let digits = String(number + 1), zeros = String(repeating: "0", count: max(0, String(count).count - digits.count))
        let words = ((url.host() ?? "") + url.path()).replacing(/[^A-Za-z0-9.]+/, with: "-")
        return zeros + digits + "-" + words.prefix(80).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
    }

    static func ending(of command: WebCommand) -> String {
        if command.asJSON { return "json" }
        switch command.kind {
        case .markdown: return "md"
        case .text, .links: return "txt"
        case .html: return "html"
        case .screenshot: return "png"
        case .pdf: return "pdf"
        case .extract: return command.asCSV ? "csv" : "json"
        }
    }

    /// - Returns: What the site asks for. Nothing when it has no such file, and everything off limits when it has trouble.
    private static func robots(of url: URL, mayBeLocal: Bool) async -> RobotsRules? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        (parts.path, parts.query, parts.fragment) = ("/robots.txt", nil, nil)
        guard let file = parts.url else { return nil }
        // The page itself says why it cannot be loaded.
        if !mayBeLocal, await PageTaker.isAtHome(file) { return nil }
        let session = URLSession(configuration: .ephemeral, delegate: mayBeLocal ? nil : NoWayHome(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await session.data(for: URLRequest(url: file, timeoutInterval: 10)),
            let status = (answer as? HTTPURLResponse)?.statusCode
        else { return nil }
        if status >= 500 || status == 429 { return .closed }
        return status == 200 ? RobotsRules(String(decoding: data.prefix(500_000), as: UTF8.self)) : nil
    }
}

/// A site that sends the question on into the home network gets nothing.
private nonisolated final class NoWayHome: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url else { return completionHandler(nil) }
        Task { await completionHandler(PageTaker.isAtHome(url) ? nil : request) }
    }
}
