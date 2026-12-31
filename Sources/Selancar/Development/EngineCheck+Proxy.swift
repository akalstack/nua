import Network
import SelancarCore
import SelancarEngine
import SwiftUI

/// A made-up proxy on this Mac. The names of the sites exist only there, so a page that comes went through it.
extension EngineCheck {
    func proxy() async {
        guard let place = LaunchOptions.value(after: "--proxy").flatMap(Int.init),
            let log = LaunchOptions.value(after: "--proxy-log")
        else { return skip("a proxy of the profile", "no --proxy") }
        let mine = store.space.proxy
        func seen() -> [String] {
            ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        func open(_ host: String, _ path: String = "page/2") { page.engine.load(URL(string: "http://\(host).sea.test/\(path)")!) }
        func arrives(_ host: String, _ name: String) async {
            open(host)
            check(
                name, await wait { self.page.failure == nil && self.page.title == "Reef map" },
                "\(String(describing: page.failure)) \(page.title)")
        }
        func use(_ kind: EngineProxy.Kind, _ port: Int, password: String? = nil) async {
            let choice = ProxyChoice(kind: kind, host: "127.0.0.1", port: port, name: password == nil ? "" : "reef")
            try? await mine.change(to: choice, password: password)
        }

        open("first")
        check("without a proxy the site does not exist", await wait { self.page.failure != nil }, page.title)

        await use(.http, place)
        // The proxy answers for encrypted sites, and has none.
        let tested = await ProfileProxy.test(mine.engineProxy!, with: URL(string: "https://tested.sea.test/")!)
        check("the test asks the proxy", tested != .works && seen().contains { $0.contains("tested.sea.test") }, "\(tested)")
        let refused = await ProfileProxy.test(mine.engineProxy!, with: URL(string: "https://locked.sea.test/")!)
        // Nua says it itself. Without that macOS asks the person for the password, in a window of its own.
        check("and says that it wants a password", refused == .wantsPassword, "\(refused)")
        await othersThanHTTP(place)
        await arrives("one", "a page comes through the proxy")
        check("the proxy saw it", seen().contains { $0.contains("one.sea.test") }, seen().suffix(5).joined(separator: " | "))

        let script = """
            if (typeof RTCPeerConnection === 'undefined') return '[]';
            const call = new RTCPeerConnection({iceServers: [{urls: 'stun:stun.sea.test:3478'}]});
            const found = [];
            call.onicecandidate = e => { if (e.candidate?.candidate) found.push(e.candidate.candidate); };
            call.createDataChannel('x');
            await call.setLocalDescription();
            await new Promise(done => setTimeout(done, 2500));
            return JSON.stringify(found);
            """
        let ways = (try? await (page.engine as? any PageActions)?.run(script, [:])) ?? "no answer"
        check("a call finds no way of its own", ways.contains("[]"), ways)
        let load = "return await fetch('/page/3').then(r => r.status + '', e => e.name)"
        let loaded = (try? await (page.engine as? any PageActions)?.run(load, [:])) ?? "no answer"
        check(
            "what the page loads goes through it", loaded.contains("200"), loaded)

        await use(.http, place, password: "tide-made-up-secret")
        await arrives("locked-one", "a proxy with a password gets it")
        await use(.http, place, password: "wrong-made-up-secret")
        open("locked-two")
        _ = await wait(6) { self.page.failure != nil }
        check(
            "a wrong password lets nothing through",
            !seen().contains { $0.contains("connect locked-two") || $0.contains("http locked-two") })

        await use(.socks5, place + 1)
        await arrives("two", "a page comes through SOCKS5")
        check(
            "which gets the name, and not a number", seen().contains("socks two.sea.test:80"),
            seen().suffix(5).joined(separator: " | "))

        // Nothing listens there.
        await use(.http, 9)
        open("three")
        check(
            "a proxy that is gone stops the page", await wait { self.page.failure != nil },
            "\(String(describing: page.failure)) \(page.title)")
        page.engine.load(pages.appending(path: "page/2"))
        _ = await wait { self.page.title == "Reef map" }
        check("sites on this Mac are reached directly", page.title == "Reef map", page.title)

        try? await mine.change(to: nil, password: nil)
        open("four")
        check(
            "without it everything is as before", await wait { self.page.failure?.trouble == .notFound },
            "\(String(describing: page.failure)) \(page.title)")
        await show("page/1")
    }
    /// What the button Test in Settings says about every kind of proxy, and what else macOS loads through one.
    private func othersThanHTTP(_ place: Int) async {
        let secret = "tide-made-up-secret", locked = URL(string: "https://locked.sea.test/")!
        // The certificate of the made-up proxy is one that nobody vouches for.
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { @Sendable _, _, done in done(true) }, .global())
        func proxy(_ kind: EngineProxy.Kind, _ port: Int, _ password: String? = nil) -> EngineProxy {
            EngineProxy(
                kind: kind, host: "127.0.0.1", port: port, name: password == nil ? "" : "reef", password: Secret(password ?? ""))
        }
        for (kind, port) in [(EngineProxy.Kind.http, place), (.https, place + 2)] {
            func says(_ password: String?, _ address: URL) async -> ProfileProxy.Answer {
                await ProfileProxy.test(proxy(kind, port, password), with: address, tls: tls)
            }
            let none = await says(nil, locked), wrong = await says("wrong-made-up-secret", locked)
            check("\(kind.rawValue): no password is not taken for a silent proxy", none == .wantsPassword, "\(none)")
            check("\(kind.rawValue): neither is a wrong one", wrong == .wrongPassword, "\(wrong)")
            // macOS lets an app load a plain page only from a name without a dot. This one exists only behind the proxy too.
            let right = await says(secret, URL(string: "http://locked-reef/page/2")!)
            check("\(kind.rawValue): the right one works", right == .works, "\(right)")
        }
        let open = await ProfileProxy.test(proxy(.socks5, place + 1), with: URL(string: "http://open-reef/page/2")!)
        check("socks5: one without a password works", open == .works, "\(open)")
        let closed = await ProfileProxy.test(proxy(.socks5, place + 3), with: locked)
        check("socks5: one that wants a password says so", closed == .wantsPassword, "\(closed)")

        // Pictures from Wikimedia take the way of the profile too, and have nobody to ask.
        for password in [nil, "wrong-made-up-secret"] {
            let picture = await FreePictures.small(locked.appending(path: "tide.png"), through: proxy(.http, place, password))
            check("a free picture does not come through a locked proxy", picture == nil)
        }
    }
}
