import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Loads one page that nobody sees and writes it out as a `WebCommand` says. The page may not open windows, load files or
/// ask for anything. It does what AI's reading does, so both see the same.
final class PageTaker: PageEngineDelegate, PageGuardian {
    struct Failure: Error {
        let end: WebCommand.End
        let words: String
    }
    struct Taken {
        var data = Data()
        var end = WebCommand.End.done
        /// For the person at the terminal, not part of what was asked for.
        var notes: [String] = []
    }

    private let command: WebCommand
    private let engine: any PageEngine
    private var wantedFile = false, wentHome = false

    init(_ command: WebCommand, on engine: any BrowserEngine, in place: NSView? = nil) {
        self.command = command
        self.engine = engine.makePage()
        self.engine.delegate = self
        (self.engine as? any PageActions)?.guardian = self
        self.engine.view.autoresizingMask = []
        self.engine.view.isHidden = false
        place?.addSubview(self.engine.view)
        self.engine.view.frame = CGRect(origin: .zero, size: command.size)
    }

    func close() {
        engine.delegate = nil
        engine.view.removeFromSuperview()
        engine.close()
    }

    func take() async throws(Failure) -> Taken {
        guard let page = engine as? any PageActions else {
            throw Failure(end: .failed, words: say("Pages cannot be read yet."))
        }
        try await expectNoHome(command.url)
        engine.load(command.url)
        try await arrive(page)
        if let now = page.documentURL { try await expectNoHome(now) }
        try await expectNoTest(page)
        if let selector = command.waitsFor { try await wait(for: selector, page) }
        await rest(page)
        try checkFailure()

        var taken = Taken()
        let status = engine.state.answer.status
        if status >= 400 {
            taken.end = .refused
            taken.notes.append(say("The site answered with \(status)."))
        }
        try await write(page, &taken)
        return taken
    }

    // MARK: Loading

    private let start = ContinuousClock.now
    private var isLate: Bool { ContinuousClock.now - start > .seconds(command.seconds) }

    private func pause(_ milliseconds: Int) async throws(Failure) {
        do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch {
            throw Failure(end: .failed, words: say("It was stopped."))
        }
    }

    private func arrive(_ page: any PageActions) async throws(Failure) {
        // The engine says that it is loading a moment later. Until then the empty page it began with is there.
        func isThere() -> Bool { page.documentURL.map { $0.scheme != "about" } ?? false }
        try await pause(80)
        while engine.state.isLoading || !isThere() {
            try checkFailure()
            if isLate {
                // Some pages never stop loading, and are there all the same.
                if isThere() { return }
                throw Failure(end: .tooLate, words: say("It took longer than \(Int(command.seconds)) seconds."))
            }
            try await pause(50)
        }
        try checkFailure()
    }

    private func wait(for selector: String, _ page: any PageActions) async throws(Failure) {
        while true {
            do { if try await page.run(PageScript.has, ["selector": selector]) == "yes" { return } } catch let error
                as PageScriptError
            {
                throw Failure(end: .misused, words: say("“\(selector)” is no CSS selector.") + " " + error.message)
            } catch {}
            try checkFailure()
            if isLate { throw Failure(end: .tooLate, words: say("“\(selector)” did not appear.")) }
            try await pause(100)
        }
    }

    /// What scripts add at the beginning is part of the page.
    private func rest(_ page: any PageActions) async {
        _ = try? await page.run(PageScript.settle, ["quiet": 400, "limit": 4000])
    }

    private func checkFailure() throws(Failure) {
        if wantedFile { throw Failure(end: .notLoaded, words: say("This address is a file, not a page.")) }
        if wentHome { throw Self.isHome }
        switch engine.state.failure {
        case .couldNotLoad(_, let reason):
            let words = engine.state.failure?.words ?? ""
            throw Failure(end: .notLoaded, words: PageTrouble.name(in: reason).map { "\(words) (\($0))" } ?? words)
        case .stopped(_, let warning) where warning.kind == .networkSignIn:
            throw Failure(end: .needsPerson, words: say("The network wants you to sign in first."))
        case .stopped:
            throw Failure(end: .dangerous, words: say("Selancar warns of this site and did not open it."))
        case .crashed: throw Failure(end: .failed, words: say("The page stopped working."))
        case nil: break
        }
    }

    /// Nothing here tries to get past one.
    private func expectNoTest(_ page: any PageActions) async throws(Failure) {
        for _ in 0..<16 {
            let json = try? await page.run(PageScript.checks, [:])
            guard let found = PageReader.decode(PageCheck?.self, json).flatMap({ $0 }), found.isPage || found.blocks else {
                return
            }
            // Many of these pages let a browser through by themselves after a moment.
            guard found.isPage, !isLate else { break }
            try await pause(500)
        }
        let words = say("The site tests whether a person is there. Open it in Selancar and do it there.")
        throw Failure(end: .needsPerson, words: words)
    }

    // MARK: The network at home

    private static var isHome: Failure {
        let words = say("This address is on your Mac or in your home network. Add --local if you want that.")
        return Failure(end: .notAllowed, words: words)
    }

    private func expectNoHome(_ url: URL) async throws(Failure) {
        if await isHome(url) { throw Self.isHome }
    }

    private func isHome(_ url: URL) async -> Bool { command.mayBeLocal ? false : await Self.isAtHome(url) }

    static func isAtHome(_ url: URL) async -> Bool {
        guard let host = url.host() else { return false }
        if LocalAddress.isLocal(host: host) { return true }
        return await Self.addresses(of: host).contains(where: LocalAddress.isLocal)
    }

    /// As the network says it, so every way to write a number counts.
    @concurrent private static func addresses(of host: String) async -> [[UInt8]] {
        var first: UnsafeMutablePointer<addrinfo>?
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        let name = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard getaddrinfo(name, nil, &hints, &first) == 0 else { return [] }
        defer { freeaddrinfo(first) }
        return sequence(first: first, next: { $0?.pointee.ai_next }).compactMap { entry in
            guard let entry = entry?.pointee, let address = entry.ai_addr else { return nil }
            switch entry.ai_family {
            case AF_INET:
                return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) }
                }
            case AF_INET6:
                return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
                }
            default: return nil
            }
        }
    }

    // MARK: Writing

    private struct Link: Codable { let url, text: String }
    private struct Pulled: Decodable { let url, title: String, rows: [[String]] }

    private func write(_ page: any PageActions, _ taken: inout Taken) async throws(Failure) {
        func ask(_ script: String, _ values: [String: any Sendable] = [:]) async throws(Failure) -> String {
            do { if let text = try await page.run(script, values) { return text } } catch let error as PageScriptError {
                throw Failure(end: .misused, words: error.message)
            } catch {}
            throw Failure(end: .failed, words: say("It could not be read."))
        }
        let title = engine.state.title, address = (page.documentURL ?? command.url).absoluteString
        switch command.kind {
        case .markdown, .text:
            let written: WrittenPage
            if let paper = try? await PaperReader.read(engine) {
                let blocks = paper.pages.enumerated().map {
                    let title = say("Page \($0 + 1)")
                    return WrittenPage.Block(text: (command.kind == .markdown ? "## \(title)" : title) + "\n\n" + $1)
                }
                written = WrittenPage(url: address, title: title, blocks: blocks)
            } else {
                let json = try await ask(PageScript.write, ["isMarkdown": command.kind == .markdown, "isWhole": command.isWhole])
                guard let found = PageReader.decode(WrittenPage.self, json) else { throw Self.unread }
                written = found
            }
            if written.leftOut > 0 {
                taken.notes.append(
                    say("This is the main text. \(written.leftOut) characters around it were left out. --whole gives everything.")
                )
            }
            if written.isCut { taken.notes.append(say("The page is longer. The rest was left out.")) }
            struct Answer: Encodable { let url, title, text: String, leftOut: Int }
            taken.data =
                command.asJSON
                ? Self.json(Answer(url: written.url, title: written.title, text: written.text, leftOut: written.leftOut))
                : Data((written.text + "\n").utf8)
        case .html:
            struct Answer: Encodable { let url, title, html: String }
            let html = try await ask(PageScript.html)
            taken.data = command.asJSON ? Self.json(Answer(url: address, title: title, html: html)) : Data((html + "\n").utf8)
        case .links:
            guard let links = PageReader.decode([Link].self, try await ask(PageScript.links)) else { throw Self.unread }
            taken.data =
                command.asJSON
                ? Self.json(links) : Data(links.map { "\($0.url)\t\($0.text)\n" }.joined().utf8)
        case .extract:
            guard let spec = command.spec,
                let found = PageReader.decode(Pulled.self, try await ask(PageScript.pull, ["spec": spec.json]))
            else { throw Self.unread }
            if spec.rows != nil, found.rows.isEmpty { taken.notes.append(say("Nothing on the page fits “\(spec.rows ?? "")”.")) }
            taken.data = command.asCSV ? Self.csv(spec, found.rows) : Self.json(spec, found.rows)
        case .screenshot: taken.data = try await picture(of: page)
        case .pdf:
            guard let data = await engine.pdf() else { throw Failure(end: .failed, words: say("The page could not be drawn.")) }
            taken.data = data
        }
    }

    private func picture(of page: any PageActions) async throws(Failure) -> Data {
        let failed = Failure(end: .failed, words: say("The page could not be drawn."))
        _ = try? await page.run(PageScript.hideBars, [:])
        await engine.didRenderCurrentSize()
        guard var image = await engine.wholePicture() else { throw failed }
        if !command.isFullPage {
            // As the page would be seen without scrolling.
            let scale = CGFloat(image.width) / max(command.size.width, 1)
            let view = CGRect(
                x: 0, y: 0, width: CGFloat(image.width),
                height: min(CGFloat(image.height), (command.size.height * scale).rounded()))
            image = image.cropping(to: view) ?? image
        }
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw failed }
        return data
    }

    private static var unread: Failure { Failure(end: .failed, words: say("It could not be read.")) }

    private static func json(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return ((try? encoder.encode(value)) ?? Data()) + Data("\n".utf8)
    }

    /// By hand, because an object in Swift forgets the order of the names.
    private static func json(_ spec: PullSpec, _ rows: [[String]]) -> Data {
        func text(_ value: String) -> String { String(decoding: json(value), as: UTF8.self).trimmingCharacters(in: .newlines) }
        func object(_ row: [String], _ edge: String) -> String {
            let lines = zip(spec.columns, row).map { "\(edge)  \(text($0.name)): \(text($1))" }
            return "\(edge){\n\(lines.joined(separator: ",\n"))\n\(edge)}"
        }
        guard spec.rows != nil else { return Data((object(rows.first ?? [], "") + "\n").utf8) }
        guard !rows.isEmpty else { return Data("[]\n".utf8) }
        return Data("[\n\(rows.map { object($0, "  ") }.joined(separator: ",\n"))\n]\n".utf8)
    }

    /// What would count as a formula in a spreadsheet stays plain text.
    private static func csv(_ spec: PullSpec, _ rows: [[String]]) -> Data {
        let rows = rows.map { TableRow(cells: $0.map { TableCell(text: $0, source: nil) }) }
        return Data(tableAsCsv(table: Table(id: "", title: "", columns: spec.columns.map(\.name), rows: rows)).utf8)
    }

    // MARK: What the page wants

    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool {
        guard url.scheme != "about" else { return true }
        guard url.scheme == "https" || url.scheme == "http" else { return false }
        if await isHome(url) {
            wentHome = true
            return false
        }
        return true
    }
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool {
        wantedFile = true
        return false
    }
    func page(_ page: any PageEngine, asks question: String) async -> Bool? { false }
    func page(_ page: any PageEngine, says message: String) -> Bool { true }
    func page(_ page: any PageEngine, asksFor permissions: [PagePermission], site: URL) async -> Bool? { false }
    func page(_ page: any PageEngine, didStart download: any PageDownload) { wantedFile = true }

    func pageDidActivate(_ page: any PageEngine) {}
    func pageComesForward(_ page: any PageEngine) {}
    func page(_ page: any PageEngine, didMoveTo index: Int, isPinned: Bool) {}
    func pageDidChange(_ page: any PageEngine) {}
    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement) { newPage.close() }
    func page(_ page: any PageEngine, opensApart url: URL) -> Bool { false }
    func pageDidClose(_ page: any PageEngine) {}
    func menuForSelection(in page: any PageEngine) -> [NSMenuItem] { [] }
}
