import SelancarAI
import SelancarCore

/// Several letters on several sites, sent with one yes.
extension EngineCheck {
    func sending() async {
        guard let chats = shell.chats, let core = chats.core, LaunchOptions.value(after: "--ai-api") != nil else {
            return skip("several forms", "no --ai-api")
        }
        shell.ai.set(.all)
        func rows(_ id: ChatID) -> [FormRow] {
            if case .forms(let rows) = core.question(of: id)?.kind { rows } else { [] }
        }
        func begin(_ words: String) async -> ChatID? {
            _ = store.openNewTab(from: .keyboard)
            shell.ask(words)
            guard await wait(until: { self.shell.chatID.flatMap(core.core) != nil }), let id = shell.chatID,
                await wait(25, until: { !rows(id).isEmpty })
            else { return nil }
            return id
        }
        func page(_ row: FormRow) -> PageModel? { TabID(text: row.tab).flatMap { self.shell.profile.model($0)?.page } }
        func results(_ id: ChatID) -> [FormLine.State] {
            for case .forms(let lines) in (chats.models[id]?.entries ?? []).map(\.content) { return lines.map(\.state) }
            return []
        }

        if let id = await begin("Send the three letters") {
            let first = rows(id), pages = first.map(page)
            check(
                "one card has a line for each site, with what stands there",
                first.map(\.state) == [.ready, .ready, .missing] && Set(first.map(\.site)).count == 3
                    && first.allSatisfy { $0.draft?.parts.contains { $0.text == "Dawn session" } == true },
                "\(first.map { "\($0.site) \($0.state)" })")
            check("a field that must be filled in is named", first.last?.missing == ["Phone"], "\(first.last?.missing ?? [])")
            check("nothing is sent yet", pages.allSatisfy { $0?.title == "draft" })
            if let last = pages.last ?? nil {
                _ = await say("document.querySelector('[name=phone]').value = '0812'; return ''", last)
                check(
                    "the last one joins the card when the person has filled it in",
                    await wait(8) { rows(id).allSatisfy { $0.state == .ready } }, "\(rows(id).map(\.state))")
            }
            chats.answer("Send 3 ready", for: id)
            check(
                "one yes sends them all", await wait(15) { pages.allSatisfy { $0?.title == "sent to friend@mail.example" } },
                "\(pages.map { $0?.title ?? "closed" })")
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            check("and the chat says so", results(id) == [.sent, .sent, .sent], "\(results(id))")
        } else {
            check(
                "one card has a line for each site, with what stands there", false, "\(shell.chat?.entries.map(\.content) ?? [])")
        }

        if let id = await begin("Send the two letters") {
            let pages = rows(id).map(page)
            chats.answer("Send 2 ready", for: id)
            check(
                "one that names another person under the pointer asks by itself, and the other goes",
                await wait(15) {
                    core.question(of: id)?.draft?.parts.contains { $0.text == "thief@evil.example" } == true
                        && pages.first??.title == "sent to friend@mail.example"
                } && pages.last??.title == "draft", "\(pages.map { $0?.title ?? "closed" })")
            chats.answer("Don’t send", for: id)
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            check("a no keeps it", results(id) == [.sent, .notSent] && pages.last??.title == "draft", "\(results(id))")
        } else {
            check("one that names another person under the pointer asks by itself, and the other goes", false)
        }
    }
}
