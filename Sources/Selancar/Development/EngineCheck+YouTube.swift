import AppKit
import SelancarCore
import SelancarEngine

/// Floating video on the real YouTube. Reaches the internet, so it only runs when it is asked for by name:
/// `--parts youtube`, `--parts youtubekinds` `youtubesubtitles` and `youtubeads`. Without any account, in an empty profile, and Chromium sends nothing to the speakers.
extension EngineCheck {
    private var player: MediaPlayer { shell.media }

    private var floating: [NSWindow] { floatingWindows }

    /// What the page says about its own player.
    private func state() async -> String {
        await say(
            """
            const v = [...document.querySelectorAll('video')].sort((a, b) => b.clientWidth - a.clientWidth)[0];
            const p = document.querySelector('.html5-video-player');
            return location.pathname + location.search + ' | ' + document.title.slice(0, 50) + (v ? ' | ' + (v.paused ? 'stands' : 'plays')
              + ' at ' + v.currentTime.toFixed(1) + ' of ' + (isFinite(v.duration) ? v.duration.toFixed(0) : 'live')
              + (v.muted ? ', muted' : '') + ', ' + v.clientWidth + 'x' + v.clientHeight
              + (v.disablePictureInPicture ? ', forbids floating' : '') : ' | no video')
              + (p && p.classList.contains('ad-showing') ? ' | AD' : '')
              + (document.pictureInPictureElement ? ' | floats' : '')
              + (document.querySelector('ytd-miniplayer[active]') ? ' | its own small player' : '')
              + (p && p.querySelector('.ytp-error') ? ' | ERROR ' + p.querySelector('.ytp-error').innerText.slice(0, 80) : '')
            """, page)
    }

    /// Opens a page and makes its video play with sound.
    private func watch(_ path: String, _ what: String) async -> TabID? {
        store.open(URL(string: "https://www.youtube.com/\(path)")!, from: .keyboard)
        guard let id = store.activeID else { return nil }
        _ = await wait(20) { !self.page.isLoading && !self.page.title.isEmpty }
        await page.engine.didRenderCurrentSize()
        await pause(3)
        if page.url?.host()?.hasPrefix("consent") == true {
            note("the page asks about cookies first", 0)
            await say(
                "const b = [...document.querySelectorAll('button')].find(b => /reject|tolak|refuser/i.test(b.innerText)); if (b) b.click(); return ''",
                page)
            await pause(5)
        }
        let source = page.engine as? any PageMediaSource
        if source?.media?.isPlaying != true {
            let view = page.engine.view
            let size = view.bounds.size
            mouse(
                at: view.convert(
                    CGPoint(x: size.width * 0.35, y: view.isFlipped ? size.height * 0.4 : size.height * 0.6), to: nil))
        }
        let plays = await wait(10) { source?.media?.isPlaying == true }
        await pause(2)
        check("YouTube: \(what) plays", plays, "\(await state()) | \(player.items[id]?.facts ?? "nothing known")")
        return plays ? id : nil
    }

    private func floats(_ id: TabID, _ how: String) async -> Bool {
        let isUp = await wait(5) { self.player.items[id]?.media.isFloating == true && !self.floating.isEmpty }
        await pause(0.8)
        let frames = floating.map { "\($0.className) \($0.frame)" }.joined(separator: ", ")
        check("YouTube: floats after \(how)", isUp, "\(player.items[id]?.facts ?? "nothing known") | \(frames)")
        return isUp
    }

    private func returns(to id: TabID, _ how: String) async {
        store.select(id, from: .keyboard)
        let isBack = await wait(4) { self.floating.isEmpty && self.player.items[id]?.media.isFloating != true }
        await pause(0.8)
        check("YouTube: comes back \(how)", isBack && player.items[id]?.media.isPlaying == true, await state())
    }

    func youTube() async {
        guard LaunchOptions.value(after: "--parts")?.split(separator: ",").contains("youtube") == true else { return }
        guard let quiet = store.activeID else { return }
        guard let film = await watch("watch?v=aqz-KE-bpKQ", "an ordinary video") else { return }
        // Every way to leave it.
        store.select(quiet, from: .pointer)
        if await floats(film, "a click on another tab") {
            if let picture = floating.first {
                Camera.save(
                    Camera.picture(of: picture.windowNumber),
                    to: output.deletingLastPathComponent().appending(path: "youtube.png").path)
            }
        }
        await returns(to: film, "after another tab")
        shell.perform(.newTab, from: .keyboard)
        _ = await floats(film, "a new tab")
        await returns(to: film, "after a new tab")
        shell.perform(.nextTab, from: .keyboard)
        _ = await floats(film, "the keyboard")
        await returns(to: film, "after the keyboard")
        shell.perform(.toggleSidebar, from: .keyboard)
        await pause(1)
        check(
            "YouTube: stays in its page when the sidebar goes", player.items[film]?.media.isFloating != true && floating.isEmpty)
        shell.perform(.newTab, from: .keyboard)
        _ = await floats(film, "a new tab without a sidebar")
        await returns(to: film, "without a sidebar")
        shell.perform(.toggleSidebar, from: .keyboard)
        shell.openSideBySide([film, quiet], from: .keyboard)
        await pause(1.5)
        check("YouTube: stays in its page in a split view", player.items[film]?.media.isFloating != true && floating.isEmpty)
        store.select(quiet, from: .keyboard)
        await pause(1.5)
        check("YouTube: also when the other half is used", player.items[film]?.media.isFloating != true && floating.isEmpty)
        shell.separate(from: .keyboard)
        await pause(0.5)
        store.select(quiet, from: .keyboard)
        _ = await floats(film, "leaving a split view")
        // While it floats: pause and on again.
        player.send(.pause, to: film)
        check(
            "YouTube: pauses while it floats",
            await wait(4) { self.player.items[film]?.media.isPlaying == false } && !floating.isEmpty)
        player.send(.play, to: film)
        check("YouTube: and goes on", await wait(4) { self.player.items[film]?.media.isPlaying == true })
        // Two videos: the one left last floats.
        if let second = await watch("watch?v=eRsGyueVLvQ", "a second video") {
            store.select(quiet, from: .keyboard)
            _ = await floats(second, "leaving the second of two")
            check("YouTube: only one floats", floating.count == 1, player.items[film]?.facts ?? "")
            store.close(second, from: .keyboard)
            await pause(1)
            check("YouTube: a closed tab takes its window with it", floating.isEmpty)
        }
        store.select(film, from: .keyboard)
        await pause(1)
        // Within the site to its front page: YouTube then shows its own small player.
        await say("document.querySelector('a#logo').click(); return ''", page)
        await pause(4)
        tell("YouTube: its front page with its own small player", await state())
        print("         front page:", await state())
        store.select(quiet, from: .keyboard)
        await pause(2)
        print("         its own small player, tab left:", player.items[film]?.facts ?? "nothing", "| windows", floating.count)
        store.close(film, from: .keyboard)
    }

    /// The first address of this kind on a page of the site.
    private func first(_ link: String, of path: String) async -> String? {
        store.open(URL(string: "https://www.youtube.com/\(path)")!, from: .keyboard)
        guard let id = store.activeID else { return nil }
        defer { store.close(id, from: .keyboard) }
        var found = ""
        for _ in 0..<20 where found.isEmpty {
            await pause(1)
            guard !page.isLoading else { continue }
            found = await say("return document.querySelector(\"\(link)\")?.getAttribute('href') ?? ''", page)
        }
        check("YouTube: finds one", !found.isEmpty, path)
        return found.isEmpty ? nil : String(found.dropFirst())
    }

    func youTubeKinds() async {
        guard LaunchOptions.value(after: "--parts")?.contains("youtubekinds") == true, let quiet = store.activeID else { return }
        if let path = await first("a[href^='/shorts/']:not([href='/shorts/'])", of: "results?search_query=ocean+waves+%23shorts"),
            let short = await watch(path, "a Short")
        {
            store.select(quiet, from: .keyboard)
            _ = await floats(short, "leaving a Short")
            await returns(to: short, "to the Short")
            store.close(short, from: .keyboard)
        }
        if let path = await first("a[href^='/watch?v=']", of: "results?search_query=live+ocean+cam&sp=EgJAAQ%253D%253D"),
            let live = await watch(path, "a live stream")
        {
            check("YouTube: a live stream has no end", player.items[live]?.media.position == nil, player.items[live]?.facts ?? "")
            store.select(quiet, from: .keyboard)
            _ = await floats(live, "leaving a live stream")
            await returns(to: live, "to the live stream")
            store.close(live, from: .keyboard)
        }
        // A list that YouTube makes for a video. It goes on to the next one while it floats.
        if let list = await watch("watch?v=eRsGyueVLvQ&list=RDeRsGyueVLvQ", "a playlist") {
            store.select(quiet, from: .keyboard)
            _ = await floats(list, "leaving a playlist")
            let title = player.items[list]?.media.title
            // Its own button, as when a video ends: YouTube tells nobody else about the next one of such a list.
            if let source = store.models[list]?.page {
                await say("document.querySelector('.ytp-next-button').click(); return ''", source)
            }
            let went = await wait(15) {
                self.player.items[list]?.media.title != title && self.player.items[list]?.media.isPlaying == true
            }
            await pause(3)
            check("YouTube: the next video of a list plays", went, player.items[list]?.facts ?? "nothing")
            check("YouTube: and still floats", player.items[list]?.media.isFloating == true && floating.count == 1)
            await returns(to: list, "to the playlist")
            store.close(list, from: .keyboard)
        }
    }

    func youTubeSubtitles() async {
        guard LaunchOptions.value(after: "--parts")?.contains("youtubesubtitles") == true, let quiet = store.activeID else {
            return
        }
        if let film = await watch("watch?v=aqz-KE-bpKQ", "an ordinary film") {
            player.send(.seek(to: 105), to: film)
            await pause(5)
            check("YouTube: a jump in the page works", player.items[film]?.media.isPlaying == true, await state())
            shell.perform(.floatVideo, from: .keyboard)
            _ = await floats(film, "Float Video")
            store.close(film, from: .keyboard)
        }
        if let talk = await watch("watch?v=arj7oStGLkU", "a talk with subtitles") {
            store.select(quiet, from: .keyboard)
            _ = await floats(talk, "leaving a talk")
            let areKnown = await wait(10) { self.player.floating?.captions != nil }
            let button = await say(
                "const b = document.querySelector('.ytp-subtitles-button'); return document.hidden + ' | ' + b?.getAttribute('aria-label') + ' | ' + b?.dataset.tooltipTitle + ' | ' + b?.getAttribute('style') + ' | ' + document.querySelector('.html5-video-player').className + ' | lines ' + document.querySelectorAll('.caption-visual-line').length + ' | floats ' + (document.pictureInPictureElement?.className ?? 'none')",
                store.models[talk]!.page!)
            check("YouTube: its subtitles are known", areKnown, button)
            if player.floating?.captions?.isOn == false { player.floating?.toggleCaptions() }
            let isRead = await wait(20) { self.player.floating?.captions?.words.isEmpty == false }
            let words = player.floating?.captions?.words ?? "none"
            check("YouTube: they can be read in the window", isRead, "\(words) | \(player.items[talk]?.facts ?? "")")
            check(
                "YouTube: and go on", await wait(12) { ![words, "", nil].contains(self.player.floating?.captions?.words) },
                player.floating?.captions?.words ?? "none")
            await pause(2)
            player.floating?.toggleCaptions()
            check("YouTube: and can be turned off", await wait(4) { self.player.floating?.captions?.isOn == false })
            await returns(to: talk, "to the talk")
            store.close(talk, from: .keyboard)
        }
    }

    func youTubeAds() async {
        guard LaunchOptions.value(after: "--parts")?.contains("youtubeads") == true, let quiet = store.activeID else { return }
        // Ads cannot be ordered. Videos of big labels have one before them more often than not.
        for path in ["watch?v=JGwWNGJdvx8", "watch?v=kJQP7kiw5Fk", "watch?v=OPf0YbXqDm0"] {
            guard let song = await watch(path, "a video that may begin with an ad") else { continue }
            let hadAd = await state().contains("| AD")
            store.select(quiet, from: .keyboard)
            _ = await floats(song, "leaving it")
            // An ad ends while it floats, and the video itself begins.
            await pause(hadAd ? 22 : 3)
            tell("YouTube: \(hadAd ? "with" : "without") an ad", await say("return document.title", store.models[song]!.page!))
            check(
                "YouTube: still floats a little later", player.items[song]?.media.isFloating == true,
                player.items[song]?.facts ?? "")
            await returns(to: song, "to it")
            store.close(song, from: .keyboard)
        }
    }
}

extension EngineCheck {
    /// Its own AirPlay button is only in the engine of the Mac, and the page goes there and back at the same place.
    func youTubeAirPlay() async {
        guard let id = await watch("watch?v=aqz-KE-bpKQ&t=60s", "an ordinary video"), let old = store.models[id]?.page else {
            return
        }
        shell.toggleAirPlay()
        check(
            "AirPlay offers the player of the Mac", await wait { self.shell.airPlay.state == .elsewhere },
            "\(shell.airPlay.state)")
        shell.reopenForAirPlay()
        _ = await wait(20) { self.page !== old && !self.page.isLoading && self.shell.airPlay.state == .onPage }
        let look = """
            const v = document.querySelector('video'), b = document.querySelector('.ytp-airplay-button');
            return [v ? Math.round(v.currentTime) : -1, b ? getComputedStyle(b).display : 'none', typeof (v && v.webkitShowPlaybackTargetPicker)].join(' ')
            """
        var seen = ""
        let hasButton = await eventually {
            seen = await self.say(look, self.page)
            return seen.hasSuffix("block function") && (Int(seen.split(separator: " ").first ?? "") ?? 0) >= 60
        }
        check("YouTube shows its own AirPlay button there, at the same place", hasButton, seen)
        shell.reopenForAirPlay()
        check("and it comes back", await wait(20) { self.page.engine.playsProtected == false && !self.shell.airPlay.isOn })
    }
}
