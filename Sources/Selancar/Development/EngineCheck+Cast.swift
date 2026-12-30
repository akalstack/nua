import AppKit
import SelancarCore
import SelancarEngine

/// Google Cast with a receiver that is a program on this Mac, from the same source as Chromium. It has to be built first, so
/// this only runs when it is asked for by name: `--parts cast`.
extension EngineCheck {
    /// How often something is in the log of the receiver.
    private func received(_ what: String) -> Int {
        guard let file = LaunchOptions.value(after: "--cast-log"), let log = FileManager.default.contents(atPath: file) else {
            return -1
        }
        // Keys and certificates are in there as they are.
        return String(decoding: log, as: UTF8.self).components(separatedBy: what).count - 1
    }
    /// Pictures and pieces of sound.
    private var frames: Int { received("[SSRC ") }
    /// A connection begins with the question whether it is a real device.
    private var connections: Int {
        received(
            "OnRead: read a message. CastMessage(source=sender-0, dest=receiver-0, namespace=urn:x-cast:com.google.cast.tp.deviceauth"
        )
    }

    /// Opens the list, and waits for the receiver in it.
    private func receiverInList() async -> (sheet: PageModel.Sheet, row: Int)? {
        shell.perform(.cast, from: .keyboard)
        var found: (PageModel.Sheet, Int)?
        _ = await wait(20) {
            guard let sheet = self.page.sheet, let row = sheet.shown.rows.firstIndex(where: { $0.title.hasPrefix("Receiver-") })
            else { return false }
            found = (sheet, row)
            return true
        }
        return found
    }

    /// The name of the app does not matter for the question.
    private static let hasDevice = """
        const all = new PresentationRequest(["cast:CC1AD845?clientId=1&autoJoinPolicy=tab_and_origin_scoped"]);
        try { return String((await all.getAvailability()).value) } catch (error) { return error.name }
        """

    /// The button of a site, as on YouTube.
    private func castingOfSite() async {
        await say(
            """
            const button = document.createElement("button");
            button.style = "position:fixed; inset:0; z-index:9";
            button.onclick = () => new PresentationRequest(["cast:CC1AD845?clientId=1&autoJoinPolicy=tab_and_origin_scoped"])
              .start().then(() => { document.title = "began" }, error => { document.title = error.name });
            document.body.append(button);
            return ""
            """, page)
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        let opens = await wait { self.page.sheet?.shown.kind == .cast }
        check(
            "the button of a site opens the same list", opens && page.sheet?.shown.casts == .site,
            "\(String(describing: page.sheet?.shown))")
        guard let sheet = page.sheet else { return }
        shell.answer(sheet, of: page, .other)
        check("which can take the whole tab instead", await wait { self.page.sheet?.shown.casts == .tab })
        if let sheet = page.sheet { shell.answer(sheet, of: page, .cancel) }
        check("and the site hears that it was closed", await wait { self.page.title.hasSuffix("Error") }, page.title)
    }

    func casting() async {
        store.open(URL(string: "\(pages)/page/1")!, from: .keyboard)
        guard let id = store.activeID else { return }
        _ = await wait { !self.page.isLoading && !self.page.title.isEmpty }
        let space = shell.space
        await pause(2)
        check("nobody is asked before the list opens", connections == 0 && page.sheet == nil, "\(connections)")
        guard let (sheet, row) = await receiverInList() else {
            return check("the receiver is in the list", false, "\(String(describing: page.sheet?.shown))")
        }
        check("the receiver is in the list", connections > 0, "\(connections)")
        shell.answer(sheet, of: page, .row(row))
        check(
            "the tab is cast", await wait(20) { space.castings.first?.device.hasPrefix("Receiver-") == true },
            "\(String(describing: page.sheet?.shown))")
        check("and the list closes", await wait { self.page.sheet == nil })
        let before = frames
        check("pictures and sound arrive there", await wait(20) { self.frames > before + 60 }, "\(before), then \(frames)")
        store.open(URL(string: "\(pages)/page/2")!, from: .keyboard)
        check(
            "the card with the end of it is there on another tab",
            await wait { self.shell.showsCasting && self.store.activeID != id })
        if let casting = space.castings.first { space.engine.cast?.stopCasting(casting.id) }
        check("it ends", await wait(10) { space.castings.isEmpty })
        await pause(2)
        let after = frames, heard = received("OnRead: read a message")
        await pause(8)
        // A connection that is there asks every five seconds whether the other side still is.
        check(
            "and nothing goes there any more", frames == after && received("OnRead: read a message") == heard,
            "\(after) pictures, \(heard) messages, then \(frames) and \(received("OnRead: read a message"))")
        let first = connections
        guard let (again, _) = await receiverInList() else { return check("the list finds it again", false) }
        check("the list finds it again", connections > first, "\(first), then \(connections)")
        shell.answer(again, of: page, .cancel)
        check("closing the list ends the search", await wait { self.page.sheet == nil })
        await pause(2)
        let quiet = received("OnRead: read a message")
        await pause(8)
        check("and the connection", received("OnRead: read a message") == quiet)
        await castingOfSite()
        guard let hidden = shell.windows?.openPrivate(from: space) else { return }
        hidden.shell.store.open(URL(string: "\(pages)/page/1")!, from: .keyboard)
        _ = await wait { hidden.shell.store.activePage.map { !$0.isLoading && !$0.title.isEmpty } == true }
        check("a private window has none", !hidden.shell.isAvailable(.cast))
        guard let there = hidden.shell.store.activePage else { return }
        let answer = await say(Self.hasDevice, there)
        check("and tells its sites of none", answer != "true", answer)
        hidden.window.close()
        window.makeKeyAndOrderFront(nil)
    }
}
