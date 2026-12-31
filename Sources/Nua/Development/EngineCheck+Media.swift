import AppKit
import class MediaPlayer.MPNowPlayingInfoCenter
import let MediaPlayer.MPMediaItemPropertyTitle
import SelancarCore
import SelancarEngine

/// The player with pages that really play: a song, a sound without a word about it, a film, something live and a call. All
/// made-up, and Chromium sends none of it to the speakers.
extension EngineCheck {
    private var player: MediaPlayer { shell.media }

    /// A page of its own that plays, begun by a click as a person does it.
    private func begin(_ name: String) async -> TabID? {
        store.open(pages.appending(path: "media/\(name)"), from: .keyboard)
        _ = await wait { self.page.url?.path() == "/media/\(name)" && !self.page.isLoading }
        await page.engine.didRenderCurrentSize()
        // What an earlier part had to say lies where the click goes.
        shell.closeNotice()
        await pause(0.4)
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil))
        let source = page.engine as? any PageMediaSource
        _ = await wait(6) { source?.media?.isPlaying == true }
        return store.activeID
    }

    private func item(_ id: TabID) -> MediaItem? { player.items[id] }

    /// A hand moves the edge of the sidebar while a film plays: it goes on, and its page is laid out once, at the end.
    private func filmBesideHeldEdge() async {
        guard await begin("film") != nil, let actions = page.engine as? any PageActions else { return }
        func edges(in view: NSView) -> [SurfaceEdge] {
            (view as? SurfaceEdge).map { [$0] } ?? view.subviews.flatMap(edges)
        }
        guard let edge = edges(in: window.stage).first(where: { $0.surface == .sidebar && !$0.isHidden }) else {
            return check("the sidebar has an edge", false)
        }
        // Frames that were drawn, how often the page got another size, and its width.
        func film() async -> [Int] {
            let script = """
                const film = document.querySelector('video'), root = document.documentElement;
                if (!root.dataset.sizes) { root.dataset.sizes = '0'; addEventListener('resize', () => root.dataset.sizes++); }
                return [film.paused ? -1 : film.getVideoPlaybackQuality().totalVideoFrames, root.dataset.sizes, innerWidth].join();
                """
            return ((try? await actions.run(script, [:])) ?? "").split(separator: ",").compactMap { Int($0) }
        }
        let width = shell.sides.sidebar, place = edge.convert(CGPoint(x: edge.bounds.midX, y: edge.bounds.midY), to: nil)
        func hand(_ type: NSEvent.EventType, _ distance: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: place.x + distance, y: place.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1)!
        }
        let before = await film()
        edge.mouseDown(with: hand(.leftMouseDown, 0))
        for step in 1...20 {
            edge.mouseDragged(with: hand(.leftMouseDragged, CGFloat(step) * 4))
            await pause(0.04)
        }
        let held = await film()
        check(
            "a film goes on while a hand moves the edge of the sidebar",
            before.count == 3 && held.count == 3 && before[0] >= 0 && held[0] > before[0], "\(before), \(held)")
        check("and its page keeps its size", before.dropFirst() == held.dropFirst(), "\(before), \(held)")
        edge.mouseUp(with: hand(.leftMouseUp, 80))
        var after: [Int] = []
        for _ in 0..<40 {
            after = await film()
            if after.count == 3, held.count == 3, after[2] < held[2], after[0] > held[0] { break }
            await pause(0.1)
        }
        await pause(0.5)
        after = await film()
        check(
            "it changes once when the hand lets go, and the film goes on",
            after.count == 3 && held.count == 3 && after[1] == held[1] + 1 && after[2] < held[2] && after[0] > held[0],
            "\(held), \(after)")
        shell.finishSidebar(at: width)
        await page.engine.didRenderCurrentSize()
        // Nothing of it plays on in the parts that follow.
        if let id = store.activeID { store.close(id, from: .keyboard) }
    }

    /// Without a TV: that the video is found, that Apple's player can load it, and what is said when it cannot go there.
    private func airPlay() async {
        guard await begin("film") != nil else { return }
        let airPlay = shell.airPlay
        shell.toggleAirPlay()
        check(
            "AirPlay has the video of the page", await wait { airPlay.state == .ready && shell.showsAirPlay }, "\(airPlay.state)")
        check("Apple's player can load it", await wait { (airPlay.position?.length ?? 0) > 1 }, "\(airPlay.position as Any)")
        check(
            "nothing plays there before a device is chosen",
            !airPlay.isPlaying && (page.engine as? any PageMediaSource)?.media?.isPlaying == true,
            "there \(airPlay.isPlaying), page \(String(describing: (page.engine as? any PageMediaSource)?.media))")
        shell.toggleAirPlay()
        check("and it ends", !airPlay.isOn && airPlay.player == nil)
        await show("page/1")
        shell.toggleAirPlay()
        check(
            "a page without a video says so", await wait { if case .refused = airPlay.state { true } else { false } },
            "\(airPlay.state)")
        shell.toggleAirPlay()
    }

    func media() async {
        guard page.engine is any PageMediaSource else { return lacks("the player") }
        await airPlay()
        await filmBesideHeldEdge()
        let quiet = store.activeID!
        guard let song = await begin("song") else { return }
        check("what plays in the tab in view is not in the player", player.rows.isEmpty && item(song)?.media.isPlaying == true)
        store.select(quiet, from: .keyboard)
        check("a song rises when its tab is left", await wait { self.player.rows == [song] })
        _ = await wait { self.item(song)?.cover != nil && self.item(song)?.color != nil }
        check(
            "with its name, its singer and its cover",
            item(song)?.media.title == "Low Tide, Late Light" && item(song)?.media.artist == "Mira Santoso"
                && item(song)?.cover != nil
                && item(song)?.color != nil, item(song)?.facts ?? "none")
        let can = item(song)?.media.abilities ?? []
        check(
            "only the buttons that this site has",
            can.isSuperset(of: [.play, .previous, .next, .seek]) && can.isDisjoint(with: [.microphone, .hangUp]),
            "\(can.rawValue)")
        check("and where it is", item(song)?.media.position.map { $0.length > 5 } == true)

        player.send(.pause, to: song)
        check("Pause works from there", await wait { self.item(song)?.media.isPlaying == false } && player.rows == [song])
        player.send(.play, to: song)
        check("and Play", await wait { self.item(song)?.media.isPlaying == true })
        player.send(.next, to: song)
        check("and the next song", await wait { self.item(song)?.media.title == "Harbour Lamps" }, item(song)?.facts ?? "")
        player.send(.pause, to: song)
        _ = await wait { self.item(song)?.media.isPlaying == false }
        player.send(.seek(to: 4), to: song)
        check(
            "and a place in it",
            await wait { self.item(song)?.media.position.map { abs($0.seconds(at: .now) - 4) < 0.6 } == true },
            item(song)?.facts ?? "")
        player.send(.play, to: song)
        _ = await wait { self.item(song)?.media.isPlaying == true }

        // Control Center shows what the app says about itself, so it can be read here.
        func told() -> String {
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String ?? "nothing"
        }
        check("Control Center has the same name", await wait { told() == "Harbour Lamps" }, told())

        store.select(song, from: .keyboard)
        check("going back takes it away", await wait { self.player.rows.isEmpty })
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows == [song] }

        await films(quiet, song)
        await backs(quiet)
        await ownWindow(quiet)
        await callsAndLive(quiet)
        await privateSong(told)

        for id in player.rows { store.close(id, from: .keyboard) }
        if store.tabs[song] != nil { store.close(song, from: .keyboard) }
        check(
            "closed tabs leave nothing behind", await wait { self.player.rows.isEmpty && self.player.items.isEmpty },
            "\(player.items.count)")
    }

    private func films(_ quiet: TabID, _ song: TabID) async {
        guard let film = await begin("film") else { return }
        store.select(quiet, from: .keyboard)
        check("two at once have two rows", await wait { self.player.rows.count == 2 })
        check(
            "a film floats when its tab is left", await wait(6) { self.item(film)?.media.isFloating == true },
            item(film)?.facts ?? "")
        store.select(film, from: .keyboard)
        check("and lands when the person goes back", await wait(6) { self.item(film)?.media.isFloating == false })
        store.select(quiet, from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true }
        player.toggleFloating(film)
        check("Float brings it back into the player", await wait(6) { self.item(film)?.media.isFloating == false })
        player.toggleFloating(film)
        check("and out of it again", await wait(6) { self.item(film)?.media.isFloating == true })
        player.toggleFloating(film)
        _ = await wait(6) { self.item(film)?.media.isFloating == false }
        player.show(film)
        check("its picture is in the open row", await wait(6) { self.item(film)?.picture != nil })
        player.show(nil)
        check("and not made for a small line", await wait { self.item(film)?.picture == nil })
        store.close(film, from: .keyboard)
        check("a closed tab takes its row with it", await wait { self.player.rows == [song] })

        guard let silent = await begin("silent") else { return }
        store.select(quiet, from: .keyboard)
        await pause(1)
        check("a silent film neither floats nor has a row", !player.rows.contains(silent), item(silent)?.facts ?? "")
        store.close(silent, from: .keyboard)
        guard let aside = await begin("aside") else { return }
        store.select(quiet, from: .keyboard)
        await pause(1.5)
        check("a small film beside a text does not float", item(aside)?.media.isFloating != true, item(aside)?.facts ?? "")
        store.close(aside, from: .keyboard)
    }

    // MARK: The window itself

    /// Its place, its proportions, its subtitles, and floating without leaving the tab.
    private func ownWindow(_ quiet: TabID) async {
        guard let film = await begin("spoken") else { return }
        check("the page in view offers it", await wait { self.shell.isAvailable(.floatVideo) }, item(film)?.facts ?? "none")
        shell.perform(.floatVideo, from: .keyboard)
        guard await wait(6, until: { self.floatingWindows.first?.alphaValue == 1 }), let window = floatingWindows.first else {
            return check("a film floats while its tab stays in view", false, item(film)?.facts ?? "none")
        }
        check("a film floats while its tab stays in view", store.activeID == film && player.floating?.id == film)
        let free = shell.stage?.freeOnScreen ?? .zero
        let end = CGPoint(x: free.maxX - FloatingPlace.margin, y: free.minY + FloatingPlace.margin)
        check(
            "it glides into the corner of the page",
            await wait { hypot(window.frame.maxX - end.x, window.frame.minY - end.y) < 2 },
            "\(window.frame) in \(free)")
        let shape = item(film).flatMap { _ in player.floating?.shape } ?? 0
        check(
            "without a bar beside the film", abs(window.frame.width / window.frame.height - shape) < 0.02,
            "\(window.frame.size), film \(shape)")
        check(
            "and the picture lies in it",
            // The picture follows once the window rests.
            await wait { window.contentView?.layer.map(Self.picturePlace)?.map { $0 == window.frame.size } == true })
        check("the film has subtitles, and they are off", await wait { self.player.floating?.captions?.isOn == false })
        player.floating?.toggleCaptions()
        check(
            "they can be read in the window",
            await wait { self.player.floating?.captions?.words == "The tide comes twice a day." },
            "\(player.floating?.captions as Any)")
        await pause(0.4)
        save(window, "floating")
        player.floating?.use(true)
        await pause(0.4)
        save(window, "floating-used")
        store.select(quiet, from: .keyboard)
        await pause(1)
        check("it goes on when another tab comes into view", player.floating?.id == film && window.isVisible)
        check("and its subtitles with it", player.floating?.captions?.words.isEmpty == false)
        guard let second = await begin("film") else { return }
        check("a film that begins in a page leaves it alone", player.floating?.id == film)
        store.select(quiet, from: .keyboard)
        check("the film left last has the window", await wait(6) { self.player.floating?.id == second })
        await pause(0.5)
        check("a film without subtitles has no button for them", player.floating != nil && player.floating?.captions == nil)
        check("and there is only one", await wait { self.floatingWindows.count == 1 }, "\(floatingWindows.count)")
        store.close(second, from: .keyboard)
        check("a closed tab takes its window with it", await wait { self.floatingWindows.isEmpty })
        store.close(film, from: .keyboard)
    }

    /// How large the engine's picture is inside of this layer. Another process draws it, so no picture of our own shows it, and
    /// once it lay just outside of its window while everything else was right.
    private static func picturePlace(in layer: CALayer) -> CGSize? {
        func find(_ layer: CALayer) -> CALayer? {
            layer.className.contains("LayerHost") ? layer : layer.sublayers?.lazy.compactMap(find).first
        }
        guard let picture = find(layer), let around = picture.superlayer else { return nil }
        // Its own upper left, and what is right of it and below.
        let start = picture.convert(CGPoint.zero, to: layer), size = around.convert(around.bounds, to: layer).size
        let inside = picture.convert(CGPoint(x: 4, y: 4), to: layer)
        return layer.bounds.insetBy(dx: -1, dy: -1).contains(start) && layer.bounds.contains(inside) ? size : nil
    }

    private func save(_ window: NSWindow, _ name: String) {
        Camera.save(
            Camera.picture(of: window.windowNumber),
            to: output.deletingLastPathComponent().appending(path: "\(name).png").path)
    }

    // MARK: The way back from the floating window

    /// The windows that show a video by itself.
    var floatingWindows: [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0 is FloatingWindow }
    }

    /// Presses a button of the floating window as VoiceOver does.
    func pressFloating(_ name: String) async -> Bool {
        guard let small = floatingWindows.first, let content = small.contentView else { return false }
        AccessibilityTree.listen()
        // Its buttons are only there while the pointer is.
        for step in 0..<3 {
            let moved = NSEvent.mouseEvent(
                with: .mouseMoved, location: CGPoint(x: small.frame.width / 2 + CGFloat(step * 4), y: small.frame.height * 0.7),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: small.windowNumber,
                context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0)
            if let moved { content.mouseMoved(with: moved) }
            await pause(0.15)
        }
        let tree = AccessibilityTree(content)
        guard let button = tree.items.first(where: { $0.role == "Button" && $0.name.hasPrefix(name) })?.object else {
            print("         no “\(name)” in", tree.items.map { "\($0.role) “\($0.name)”" })
            return false
        }
        // SwiftUI's buttons answer without saying that they follow the protocol.
        _ = button.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        return true
    }

    /// Leaves a film in every way there is, and comes back with the button of its window.
    private func backs(_ quiet: TabID) async {
        guard let center = shell.windows, let film = await begin("film") else { return }
        func back(_ from: String, isPaused: Bool = false, in window: BrowserWindow? = nil) async {
            let window = window ?? self.window
            guard await wait(6, until: { self.item(film)?.media.isFloating == true && !self.floatingWindows.isEmpty }) else {
                return check("back from \(from): it floats before", false, item(film)?.facts ?? "nothing")
            }
            await pause(0.5)
            let there = seconds(film)
            let isPressed = await pressFloating("Back to Tab")
            let isBack = await wait(3) { self.store.activeID == film && self.floatingWindows.isEmpty }
            check(
                "back from \(from)", isPressed && isBack && window.isVisible && window.shell === self.shell,
                "pressed \(isPressed), its tab \(store.activeID == film), windows left \(floatingWindows.count)")
            await pause(0.7)
            let after = seconds(film)
            check(
                "and it goes on where it was",
                item(film)?.media.isPlaying == !isPaused && item(film)?.media.isFloating == false
                    && (isPaused ? abs(after - there) < 0.3 : after - there > 0.4 || after < there), "\(there) to \(after)")
        }
        store.select(quiet, from: .keyboard)
        await back("another tab")
        store.openNewTab(from: .keyboard)
        await back("a new tab")
        shell.openSettings(nil)
        let settings = store.activeID
        await back("Settings")
        // The parts after this one count the tabs.
        if let settings, settings != film { store.close(settings, from: .keyboard) }
        store.select(quiet, from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true }
        player.send(.pause, to: film)
        _ = await wait { self.item(film)?.media.isPlaying == false }
        await back("a paused video", isPaused: true)
        player.send(.play, to: film)
        _ = await wait { self.item(film)?.media.isPlaying == true }
        store.setPinned(true, [film], from: .keyboard)
        store.select(quiet, from: .keyboard)
        await back("a pinned tab")
        store.setPinned(false, [film], from: .keyboard)
        store.select(quiet, from: .keyboard)
        shell.foldTabs(from: .keyboard)
        await back("a folded list of tabs")
        shell.unfoldTabs()
        // Another window lies over it.
        let other = center.open(shell.space.profile)
        other.shell.store.open(pages.appending(path: "page/3"), from: .keyboard)
        store.openNewTab(from: .keyboard)
        await back("another window")
        other.window.close()
        // This window shows another profile.
        store.openNewTab(from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true }
        let guest = center.addProfile("Harbour")
        center.show(guest.id, in: window, from: .keyboard)
        await pause(1)
        await back("another profile")
        store.openNewTab(from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true }
        window.miniaturize(nil)
        await pause(1.2)
        await back("the Dock")
        // Its buttons would lie at the end of the sidebar, where the parts after this one click.
        await center.remove(guest.id)
        check("the other profile is gone", window.shell === shell && !center.hasSeveralProfiles)
        // And the cross.
        store.select(quiet, from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true && !self.floatingWindows.isEmpty }
        await pause(0.5)
        let isClosed = await pressFloating("Close")
        check("the cross closes it", await wait { self.floatingWindows.isEmpty } && isClosed && store.activeID == quiet)
        await pause(0.6)
        store.select(film, from: .keyboard)
        store.select(quiet, from: .keyboard)
        await pause(1.2)
        check("and it stays closed for this tab", floatingWindows.isEmpty)
        store.close(film, from: .keyboard)
    }

    private func seconds(_ id: TabID) -> Double { item(id)?.media.position?.seconds(at: .now) ?? -1 }

    private func callsAndLive(_ quiet: TabID) async {
        guard let plain = await begin("plain") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(plain) }
        check(
            "a page that says nothing about its sound has no buttons for songs",
            item(plain)?.media.abilities.contains(.play) == true
                && item(plain)?.media.abilities.isDisjoint(with: [.next, .previous]) == true,
            item(plain)?.facts ?? "none")
        store.close(plain, from: .keyboard)

        guard let live = await begin("live") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(live) }
        check(
            "something live has no place in it", item(live) != nil && item(live)?.media.position == nil,
            item(live)?.facts ?? "none")
        store.close(live, from: .keyboard)

        guard let call = await begin("call") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(call) }
        check(
            "a call is one", item(call)?.media.isCall == true && item(call)?.media.microphoneIsOn == true,
            item(call)?.facts ?? "none")
        player.send(.microphone, to: call)
        check("its microphone can be turned off from there", await wait { self.item(call)?.media.microphoneIsOn == false })
        player.send(.camera, to: call)
        check("and its camera", await wait { self.item(call)?.media.cameraIsOn == false })
        player.send(.hangUp, to: call)
        check("and it can be left", await wait(6) { self.item(call)?.media.isCall != true }, item(call)?.facts ?? "none")
        store.close(call, from: .keyboard)
    }

    /// Its own window may show it. Nothing outside of it may know its name.
    private func privateSong(_ told: () -> String) async {
        guard let center = shell.windows else { return }
        let ours = player.rows
        for id in ours { player.send(.pause, to: id) }
        let other = center.openPrivate(from: shell.space)
        let there = other.shell.store
        there.open(pages.appending(path: "media/song"), from: .keyboard)
        _ = await wait { there.activePage?.url?.path() == "/media/song" && there.activePage?.isLoading == false }
        guard let hidden = there.activePage else { return }
        await hidden.engine.didRenderCurrentSize()
        await pause(0.4)
        let view = hidden.engine.view
        mouse(
            at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil),
            in: other.window)
        let isPlaying = await wait(6) { (hidden.engine as? any PageMediaSource)?.media?.isPlaying == true }
        await pause(1.5)
        check("a private window plays too", isPlaying, (hidden.engine as? any PageMediaSource)?.media?.title ?? "nothing")
        check("and its song is in no other player", player.rows == ours)
        check("nor its name in Control Center", !told().contains("Low Tide"), told())
        other.window.close()
        window.makeKeyAndOrderFront(nil)
    }

    /// The Mac's own decoders and encoders, on a page that says itself what works.
    func codecs() async {
        await show("media/codecs")
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil))
        _ = await wait(90) { self.page.title == "Codecs done" }
        let before = await say("return document.getElementById('p').textContent", page)
        for line in before.split(separator: "\n") {
            let bad = ["FAILS", "stands still", "NOT", "nothing", "sound false"].contains { line.contains($0) }
            check("codecs", !bad, String(line))
        }
        check("the page tried them all", page.title == "Codecs done", page.title)
    }
}
