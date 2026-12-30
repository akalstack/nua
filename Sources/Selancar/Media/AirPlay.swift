import AVFoundation
import AVKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The video or sound of a page on a TV or speaker. macOS only offers this for its own player and something that has an
/// address, so that player plays it from the same address, and the page waits. macOS finds the devices and shows them.
@Observable
final class AirPlay {
    enum State: Equatable {
        case off, ready, plays
        /// Why this cannot go there, in words for the person.
        case refused(String)
        /// The site has a button of its own for it, but shows it only in the engine of the Mac. The page can go on there.
        case elsewhere
        /// It is there now.
        case onPage
    }
    /// What a page has, as `PageScript.film` finds it.
    struct Film: Decodable, Equatable {
        var kind: String
        var url = ""
        var time = 0.0
        var isPlaying = false
    }

    private(set) var state = State.off
    private(set) var title = ""
    private(set) var isPlaying = false
    private(set) var position: PageMedia.Position?
    @ObservationIgnored private(set) var tab: TabID?
    @ObservationIgnored private(set) var player: AVPlayer?
    @ObservationIgnored private weak var page: PageModel?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var film: Film?

    var isOn: Bool { state != .off }

    /// The player of YouTube brings its own AirPlay button in the engine of the Mac, seen on 2026-12-30. It cuts its videos into
    /// pieces, so there is no other way. Others may do the same. They come here when somebody has seen it.
    static func hasOwnButton(_ url: URL?) -> Bool {
        ["www.youtube.com", "m.youtube.com"].contains(url?.host()?.lowercased())
    }

    /// The same video, from the second it is at.
    static func address(_ url: URL, at seconds: Double) -> URL {
        guard url.path().hasPrefix("/watch"), seconds.isFinite, seconds >= 1, seconds < 1e6,
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        parts.queryItems =
            (parts.queryItems ?? []).filter { $0.name != "t" } + [URLQueryItem(name: "t", value: "\(Int(seconds))s")]
        return parts.url ?? url
    }

    /// - Returns: Why not, or nil.
    static func refusal(_ film: Film?, isPrivate: Bool, hasProxy: Bool) -> String? {
        if isPrivate { return say("AirPlay is not for private windows, because your TV would hear the address of the video.") }
        if hasProxy { return say("This profile uses a proxy, and AirPlay would go around it.") }
        switch film?.kind {
        case "address": return nil
        case "pieces":
            return say(
                "This site sends its video in pieces, and AirPlay needs one address. Screen Mirroring in Control Center can show the page on your TV instead."
            )
        case "locked": return say("This video is protected, so it only plays in the page.")
        default: return say("There is no video or sound on this page that AirPlay can take.")
        }
    }

    func begin(_ film: Film?, of page: PageModel, in tab: TabID, isPrivate: Bool, hasProxy: Bool, hasMacEngine: Bool = false) {
        stop()
        (self.tab, self.page, title) = (tab, page, page.displayTitle)
        let mayGo = Self.refusal(.init(kind: "address"), isPrivate: isPrivate, hasProxy: hasProxy) == nil
        if mayGo, film?.kind == "pieces", hasMacEngine, Self.hasOwnButton(page.url) {
            state = page.engine.playsProtected ? .onPage : .elsewhere
            return
        }
        if let no = Self.refusal(film, isPrivate: isPrivate, hasProxy: hasProxy) { return state = .refused(no) }
        guard let film, let url = URL(string: film.url) else { return }
        self.film = film
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: []]))
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        self.player = player
        state = .ready
        // A TV says that it is there. A speaker does not, so there is a button for Play as well.
        watches = [
            player.observe(\.isExternalPlaybackActive) { [weak self] player, _ in
                let isActive = player.isExternalPlaybackActive
                Task { @MainActor in if isActive, self?.state == .ready { self?.play() } }
            },
            player.observe(\.timeControlStatus) { [weak self] _, _ in Task { @MainActor in self?.look() } },
            item.observe(\.status) { [weak self] item, _ in
                let isBad = item.status == .failed
                Task { @MainActor in
                    guard let self else { return }
                    if isBad { self.fail() } else { self.look() }
                }
            },
        ]
    }

    /// The page came over for it.
    func isOnPage(_ page: PageModel, in tab: TabID) {
        stop()
        (self.tab, self.page, title, state) = (tab, page, page.displayTitle, .onPage)
    }

    private func fail() {
        let words = say("The site gives this video only to its own page, so AirPlay cannot take it.")
        let place = (tab, page, title)
        stop()
        (tab, page, title) = place
        state = .refused(words)
    }

    private func look() {
        guard let player, state != .off else { return }
        isPlaying = player.timeControlStatus != .paused
        let length = player.currentItem?.duration.seconds ?? .nan, now = player.currentTime().seconds
        position =
            length.isFinite && length > 0
            ? .init(
                seconds: now.isFinite ? now : 0, length: length, rate: player.timeControlStatus == .playing ? 1 : 0, told: Date())
            : nil
    }

    func toggle() { if isPlaying { player?.pause() } else { play() } }

    /// From where the page is. The page waits meanwhile.
    private func play() {
        guard let player else { return }
        guard state == .ready else { return player.play() }
        state = .plays
        Task {
            let json = try? await actions?.run(PageScript.film, ["pauses": true])
            if let now = PageReader.decode(Film.self, json), now.url == film?.url { film?.time = now.time }
            await player.seek(to: CMTime(seconds: film?.time ?? 0, preferredTimescale: 600))
            player.play()
        }
    }

    private var actions: (any PageActions)? { page?.engine as? any PageActions }

    func seek(to seconds: Double) {
        Task {
            await player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
            look()
        }
    }

    /// The page goes on from there, when it still shows the same.
    func stop() {
        if state == .plays, let player, let film {
            let time = player.currentTime().seconds, page = actions
            Task { _ = try? await page?.run(PageScript.filmGoesOn, ["url": film.url, "time": time.isFinite ? time : film.time]) }
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        if let host = film.flatMap({ URL(string: $0.url) }) { Self.forgetCookies(of: host) }
        watches = []
        (player, film, page, tab, position, isPlaying, state) = (nil, nil, nil, nil, nil, false, .off)
    }

    /// Apple's player keeps those of the site beside ours, where Clear History would not find them.
    private static func forgetCookies(of url: URL) {
        let shelf = HTTPCookieStorage.shared
        for cookie in shelf.cookies(for: url) ?? [] { shelf.deleteCookie(cookie) }
    }
}

extension ShellModel {
    var canAirPlay: Bool { airPlay.isOn || view == .page && store.activePage?.engine is any PageActions }
    /// While it plays elsewhere, it can be paused from every tab.
    var showsAirPlay: Bool {
        airPlay.isOn && view == .page && (airPlay.state == .plays || airPlay.tab == store.activeID)
    }

    func toggleAirPlay() {
        guard !airPlay.isOn else { return withAnimation(motion.fade) { airPlay.stop() } }
        guard let id = store.activeID, let page = store.activePage, let engine = page.engine as? any PageActions else { return }
        Task {
            let json = try? await engine.run(PageScript.film, ["pauses": false])
            guard store.models[id]?.page === page else { return }
            withAnimation(motion.fade) {
                airPlay.begin(
                    PageReader.decode(AirPlay.Film.self, json), of: page, in: id, isPrivate: space.isPrivate,
                    hasProxy: space.proxy.isOn, hasMacEngine: space.playback != nil)
            }
        }
    }

    /// The page goes on in the engine of the Mac, where the site has its own AirPlay button, or comes back. Nothing is
    /// remembered for the site: the next video opens as always.
    func reopenForAirPlay() {
        guard let id = airPlay.tab, let page = store.models[id]?.page, let url = page.url else { return }
        let goes = airPlay.state == .elsewhere
        Task {
            let json = try? await (page.engine as? any PageActions)?.run(PageScript.film, ["pauses": false])
            let time = PageReader.decode(AirPlay.Film.self, json)?.time ?? 0
            guard store.models[id]?.page === page, page.url == url else { return }
            airPlay.stop()
            await store.reopen(id, isProtected: goes, at: AirPlay.address(url, at: time))
            guard goes, let next = store.models[id]?.page, next.engine.playsProtected else { return }
            withAnimation(motion.fade) { airPlay.isOnPage(next, in: id) }
        }
    }
}

/// At the lower edge of the page: the button of macOS that shows the devices, and what plays there.
struct AirPlayCard: View {
    let shell: ShellModel
    let airPlay: AirPlay
    static func size(_ state: AirPlay.State) -> CGSize {
        CGSize(width: 440, height: state == .elsewhere || state == .onPage ? 132 : 92)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let player = airPlay.player {
                RoutePicker(player: player).frame(width: 36, height: 36)
                IconButton(
                    symbol: airPlay.isPlaying ? "pause.fill" : "play.fill", label: airPlay.isPlaying ? say("Pause") : say("Play")
                ) { airPlay.toggle() }
            }
            VStack(alignment: .leading, spacing: 4) {
                switch airPlay.state {
                case .refused(let why):
                    Text(why).words(13).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                case .elsewhere:
                    answer(
                        say(
                            "YouTube has its own AirPlay button, but only in the player of the Mac. The page opens again there, at the same place. You may have to sign in again, and extensions and ad blocking are off there."
                        ), say("Open There"))
                case .onPage:
                    answer(
                        say("This page uses the player of the Mac now. Choose AirPlay in the player of YouTube."), say("Go Back"))
                case .ready:
                    Text(airPlay.title).words(13, .medium).foregroundStyle(Theme.ink).fadesOut()
                    Text(say("Choose a TV or speaker, then press Play.")).words(12).foregroundStyle(Theme.quiet)
                default:
                    Text(airPlay.title).words(13, .medium).foregroundStyle(Theme.ink).fadesOut()
                    if let position = airPlay.position {
                        MediaBar(position: position, seek: { airPlay.seek(to: $0) }).frame(height: MediaBar.height)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(symbol: "xmark", label: say("End AirPlay"), size: 28, iconSize: 11) { shell.toggleAirPlay() }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("AirPlay"))
    }
}

extension AirPlayCard {
    private func answer(_ words: String, _ button: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(words).words(12).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Button(button) { shell.reopenForAirPlay() }.buttonStyle(.quiet)
        }
    }
}

private struct RoutePicker: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        view.setAccessibilityLabel(say("Choose a TV or speaker"))
        return view
    }
    func updateNSView(_ view: AVRoutePickerView, context: Context) { if view.player !== player { view.player = player } }
}
