import AppKit
import SelancarCore
import SelancarEngine
import SelancarLanguage

/// What Selancar keeps and the engine gets a copy of: bookmarks, history, and the choices about sites. A made-up extension
/// from `Tools/demo/extensions.py` looks at the engine's side.
extension EngineCheck {
    private struct Seen: Decodable {
        var step: String
        var error: String?
        var visits: [String]
    }

    func marksAndVisits() async {
        guard let engine = store.space.extensions.engine, let folder = LaunchOptions.value(after: "--window-extensions") else {
            return
        }
        let shelf = store.space.library.shelf
        let old = Bookmark("Harbour", url: URL(string: "https://harbour.example/")!)
        shelf.change {
            $0.insert([Bookmark(folder: "Places", [old]), Bookmark("Wax", url: URL(string: "https://wax.example/")!)])
        }
        let problem = await engine.loadExtension(at: URL(filePath: folder).appending(path: "marks"))
        var button: ExtensionButton? { shell.extensions.buttons.first { $0.name == "Marks test" } }
        var said: String { button?.tooltip.components(separatedBy: "\n").first ?? "" }
        guard await wait(8, until: { said == "ready" }) else { return check("the extension loads", false, problem ?? said) }

        var asked = 0
        func ask(_ step: String) async -> (seen: Seen?, marks: String) {
            asked += 1
            if page.url?.path() != "/page/1" { await show("page/1") }
            // What it shall do stands behind the address, with a number to know the answer by.
            let name = "\(step)-\(asked)"
            page.engine.load(URL(string: pages.appending(path: "page/1").absoluteString + "#" + name)!)
            _ = await wait(5) { self.page.url?.fragment() == name && !self.page.isLoading }
            guard let button else { return (nil, "") }
            shell.extensions.press(button.id)
            _ = await wait(5) { said.contains("\"step\":\"\(name)\"") }
            let marks = said.range(of: "\"marks\":").map { said[$0.upperBound...] }?.components(separatedBy: ",\"visits\"").first
            return (try? JSONDecoder().decode(Seen.self, from: Data(said.utf8)), marks ?? said)
        }
        func ours(_ items: [Bookmark]) -> String {
            "["
                + items.map { $0.isFolder ? "[\"\($0.title)\",\(ours($0.children))]" : "\"\($0.title)\"" }
                .joined(separator: ",") + "]"
        }
        func same(_ step: String, _ name: String) async -> Seen? {
            let answer = await ask(step)
            let isSame = await wait(3) { ours(shelf.bookmarks.items) == answer.marks }
            check(
                name, isSame && answer.seen?.error == nil,
                "\(answer.marks), here \(ours(shelf.bookmarks.items)) \(answer.seen?.error ?? "")")
            return answer.seen
        }
        _ = await same("list", "an extension sees our bookmarks")
        _ = await same("add", "what it adds is in ours")
        _ = await same("rename", "what it renames and moves is so in ours")
        check(
            "the ones from before are still the same", shelf.bookmarks[old.id]?.title == "Harbour",
            ours(shelf.bookmarks.items))
        let before = shelf.bookmarks
        shelf.change { $0.insert((1...4).map { Bookmark("Bay \($0)", url: URL(string: "https://bay\($0).example/")!) }) }
        let full = shelf.bookmarks
        _ = await same("clear", "it can take all away")
        check(
            "the person hears of it", shell.notice?.action?.title == SelancarLanguage.say("Undo"),
            shell.notice?.text ?? "no notice")
        shell.notice?.action?.run()
        check("Undo brings them back", shelf.bookmarks == full, ours(shelf.bookmarks.items))
        _ = await same("list", "also for the extension")
        shelf.change { $0 = before }

        // The history, on both sides.
        for path in ["page/2", "page/3"] { await show(path) }
        var far = URLComponents(url: pages.appending(path: "page/2"), resolvingAgainstBaseURL: false)!
        far.host = "shore.example"
        page.engine.load(far.url!)
        _ = await wait { self.page.url?.host() == "shore.example" && !self.page.isLoading }
        let library = store.space.library, site = pages.host()!
        func visits() async -> (theirs: [String], ours: [String]) {
            let theirs = await ask("list").seen?.visits ?? ["?"]
            return (theirs, await library.history.pages(limit: 500).map { "\($0.url.host() ?? "")\($0.url.path())" })
        }
        var now = await visits()
        check(
            "both know the pages",
            [now.theirs, now.ours].allSatisfy { $0.contains("\(site)/page/2") && $0.contains("shore.example/page/2") },
            "\(now)")
        let undo = await library.delete([pages.appending(path: "page/2")])
        now = await visits()
        check("one page is gone from both", ![now.theirs, now.ours].contains { $0.contains("\(site)/page/2") }, "\(now)")
        check("and only that one", [now.theirs, now.ours].allSatisfy { $0.contains("\(site)/page/3") }, "\(now)")
        await undo()
        now = await visits()
        check("Undo brings it back to both", [now.theirs, now.ours].allSatisfy { $0.contains("\(site)/page/2") }, "\(now)")
        let undoSite = await library.deleteHistory(of: far.url!.siteName)
        now = await visits()
        check("a site is gone from both", !(now.theirs + now.ours).contains { $0.hasPrefix("shore.example") }, "\(now)")
        await undoSite()
        now = await visits()
        check(
            "Undo brings the site back to both", [now.theirs, now.ours].allSatisfy { $0.contains("shore.example/page/2") },
            "\(now)")
        await library.deleteHistory(since: .now.addingTimeInterval(-3600))
        now = await visits()
        // The page of this question was opened after it.
        check("the last hour is gone from both", Set(now.theirs + now.ours) == ["\(site)/page/1"], "\(now)")
        await show("page/2")
        await library.deleteHistory(since: nil)
        now = await visits()
        check("everything is gone from both", Set(now.theirs + now.ours) == ["\(site)/page/1"], "\(now)")
        engine.removeExtension(button?.id ?? "")
    }

    func tracks() async {
        guard let choices = store.space.engine.choices else { return }
        var top = URLComponents(url: pages.appending(path: "embedding"), resolvingAgainstBaseURL: false)!
        top.host = "shore.example"
        func embedded() async -> String {
            await show("page/1")
            page.engine.load(top.url!)
            _ = await wait(5) { self.page.title.hasPrefix("Embedding|") }
            return page.title
        }
        check("another site inside a page has cookies at first", await embedded() == "Embedding|yes", page.title)
        choices.setBlocksOtherCookies(true)
        check("not with the switch", await embedded() == "Embedding|no", page.title)
        choices.setSitesWithOtherCookies(["shore.example"])
        check("again on a site that is allowed", await embedded() == "Embedding|yes", page.title)
        choices.setSitesWithOtherCookies([])
        check("and no more without it", await embedded() == "Embedding|no", page.title)
        choices.setBlocksOtherCookies(false)
        check("and all is as before", await embedded() == "Embedding|yes", page.title)

        func signal() async -> String {
            page.engine.load(pages.appending(path: "signal"))
            _ = await wait(5) { self.page.title.hasPrefix("Signal|") && !self.page.isLoading }
            let title = page.title
            await show("page/1")
            return title
        }
        let quiet = await signal()
        check(
            "sites hear nothing about selling data at first", quiet.hasPrefix("Signal|none|") && !quiet.hasSuffix("true"), quiet)
        choices.setAsksNotToSell(true)
        let asks = await signal()
        check("with the switch the request and the script say so", asks == "Signal|1|true", asks)
        choices.setAsksNotToSell(false)
        let after = await signal()
        check("and without it neither", after == quiet, after)
    }

    func letters() async {
        guard store.space.engine.choices != nil else { return }
        let sites = store.space.sites
        await show("letters")
        guard await wait(5, until: { self.shell.question?.opens?.kind == .mail }), let question = shell.question else {
            return check("a site may ask to open email links", false, page.title)
        }
        check("a site may ask to open email links", true, question.text)
        shell.answer(question, true)
        await pause(0.5)
        window.stage.focusPage()
        mouse(at: page.engine.view.convert(CGPoint(x: 60, y: page.engine.view.bounds.midY), to: nil))
        check(
            "then such a link opens there", await wait(5) { self.page.title.hasPrefix("New letter to=mailto%3Areef") }, page.title
        )
        await show("letters")
        await pause(1)
        check("it does not ask again", shell.question == nil, shell.question?.text ?? "")
        sites.change { $0.openLinks(.mail, with: nil) }
        await show("page/1")
    }

    /// The Mac may stand on its charger, so this turns it on by hand.
    func energy() async {
        guard let choices = store.space.engine.choices else { return }
        await show("clock")
        await pause(3)
        let usual = await Self.rates(of: page).frames
        // A dark or covered screen shows no frames, and then there is nothing to compare.
        guard usual >= 45 else { return skip("pages draw less often while energy is saved", "only \(usual) frames a second") }
        choices.setEnergySaver(.always)
        await pause(3)
        let saving = await Self.rates(of: page).frames
        check("pages draw less often while energy is saved", saving <= 35 && saving >= 20, "\(saving), usually \(usual)")
        choices.setEnergySaver(.off)
        await pause(3)
        let after = await Self.rates(of: page).frames
        check("and as before afterwards", after >= usual * 9 / 10, "\(after), usually \(usual)")
        choices.setEnergySaver(PageChoices.energySaver)
    }
}
