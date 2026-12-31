import Foundation
import SelancarAI
import SelancarEngine

/// What AI gets of a page: the main text of an article, and everything where that is not clear.
extension EngineCheck {
    /// Public pages of different kinds. The last ones have to stay whole.
    static let readPages = [
        "en.wikipedia.org/wiki/Tide", "id.wikipedia.org/wiki/Pasang_laut",
        "developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/table",
        "docs.python.org/3/library/json.html", "stackoverflow.com/questions/231767/what-does-the-yield-keyword-do-in-python",
        "news.ycombinator.com/item?id=1", "github.com/servo/servo", "www.gutenberg.org/cache/epub/1342/pg1342-images.html",
        "www.nasa.gov/image-article/apollo-11-mission-overview/", "www.w3.org/TR/WCAG22/",
        "blog.rust-lang.org/2015/05/15/Rust-1.0/",
        "www.gov.uk/register-to-vote", "www.who.int/news-room/fact-sheets/detail/malaria",
        "www.allrecipes.com/recipe/10813/best-chocolate-chip-cookies/",
        "www.paulgraham.com/greatwork.html", "www.bbc.com", "www.detik.com", "duckduckgo.com/html/?q=tide+tables",
        "books.toscrape.com/", "www.openstreetmap.org", "httpbin.org/forms/post", "www.apple.com/macbook-air/",
        "www.theguardian.com/environment/2021/oct/14/climate-change-happening-now-stats-graphs-maps-cop26",
        "arstechnica.com/gadgets/2020/11/hands-on-with-the-apple-m1-a-seriously-fast-x86-competitor/",
        "www.bbc.com/news/science-environment-24021772", "www.nature.com/articles/171737a0",
        "css-tricks.com/snippets/css/a-guide-to-flexbox/", "www.mozilla.org/en-US/about/manifesto/",
    ]

    func mainText() async {
        guard let read = await parts(of: "hands/article") else { return check("an article can be read", false) }
        let (given, left) = Self.split(read)
        check("of an article AI gets the text", given.contains("Why the sea moves") && given.contains("Paragraph 19"))
        check("and its links", given.contains("More about the moon"), given)
        check(
            "menus, side columns and the footer are left out",
            !given.contains("Topic") && !given.contains("Most read") && !given.contains("Imprint")
                && left.contains("--- header") && left.contains("--- side") && left.contains("--- footer"), given)
        check("a warning and a question stay", given.contains("High water warning") && given.contains("Agree"), given)
        check("and so does the day it was written", given.contains("3 May 2026"), given)
        let shelf = await parts(of: "hands/shelf").map(Self.split)
        check(
            "a page where something can be bought stays whole",
            shelf?.given.contains("sold as it is") == true && shelf?.left == "")
    }

    private func parts(of path: String) async -> [PagePart]? {
        await show(path)
        guard let engine = page.engine as? any PageActions, let json = try? await engine.run(PageScript.read, [:]) else {
            return nil
        }
        return try? await PageReader.page(json).parts
    }

    /// Reaches the internet, so it only runs when it is asked for by name: `--parts readsizes`. In an empty profile.
    /// What was given and what was left out go to `--read-into`, to be compared by eye.
    func readSizes() async {
        guard LaunchOptions.value(after: "--parts")?.contains("readsizes") == true else { return }
        let folder = ProcessInfo.processInfo.environment["SELANCAR_READ_INTO"].map { URL(filePath: $0) }
        for site in Self.readPages {
            guard let url = URL(string: "https://\(site)") else { continue }
            page.engine.load(url)
            _ = await wait(3) { self.page.isLoading }
            _ = await wait(15) { !self.page.isLoading }
            await pause(1.5)
            guard let engine = page.engine as? any PageActions, let json = try? await engine.run(PageScript.read, [:]),
                let read = try? await PageReader.page(json)
            else { check("\(site) can be read", false); continue }
            let (given, left) = Self.split(read.parts)
            let all = given.count + left.count, element = read.parts.count { if case .element = $0 { true } else { false } }
            note(
                "\(site): \(all) to \(given.count) characters, \(element) elements, saves percent",
                Double(left.count * 100 / max(1, all)))
            if let folder {
                let name = site.replacing("/", with: "_").prefix(80)
                try? given.write(to: folder.appending(path: "\(name).given.txt"), atomically: true, encoding: .utf8)
                try? left.write(to: folder.appending(path: "\(name).left.txt"), atomically: true, encoding: .utf8)
            }
        }
    }

    /// The words AI gets, and those it is only told about.
    static func split(_ parts: [PagePart]) -> (given: String, left: String) {
        var given: [String] = [], left: [String] = [], around = ""
        for part in parts {
            let line: String
            switch part {
            case .around(let place):
                around = place
                if !place.isEmpty { left.append("--- \(place)") }
                continue
            case .heading(_, let text): line = "# " + text
            case .text(let text): line = text
            case .element(let facts, _):
                line = "[\(facts.role)] \(facts.label) \(facts.href.flatMap { URL(string: $0)?.path() } ?? "")"
            }
            if around.isEmpty { given.append(line) } else { left.append(line) }
        }
        return (given.joined(separator: "\n"), left.joined(separator: "\n"))
    }
}
