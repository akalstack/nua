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

    func begin(_ film: Film?, of page: PageModel, in tab: TabID, isPrivate: Bool, hasProxy: Bool) {
        stop()
        (self.tab, self.page, title) = (tab, page, page.displayTitle)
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
                    hasProxy: space.proxy.isOn)
            }
        }
    }
}

/// At the lower edge of the page: the button of macOS that shows the devices, and what plays there.
struct AirPlayCard: View {
    let shell: ShellModel
    let airPlay: AirPlay
    static let size = CGSize(width: 440, height: 92)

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
