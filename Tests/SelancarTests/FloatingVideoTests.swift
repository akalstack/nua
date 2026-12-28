import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// The window of a floating video, with a page that only says that it has one.
extension AppTests {
    @Suite struct FloatingVideoTests {
        private let engine = MediaEngine()
        private let shell: ShellModel
        private let window: BrowserWindow
        private var player: MediaPlayer { shell.media }
        private static let film: PageMedia.Abilities = [.play, .step, .seek, .float]

        init() {
            (shell, window) = testWindow(engine: engine)
            Preferences.floatingPlace = .usual
            AccessibilityTree.listen()
        }

        @discardableResult private func open(_ media: PageMedia?) throws -> (TabID, PlayingPage) {
            let id = shell.store.open(try #require(URL(string: "https://waves.example/\(engine.pages.count)")), from: .keyboard)
            let page = try #require(shell.store.models[id]?.page?.engine as? PlayingPage)
            page.media = media
            return (id, page)
        }

        private func media(_ abilities: PageMedia.Abilities = film, isCall: Bool = false, lasts: Bool = true) -> PageMedia {
            PageMedia(
                title: "Dawn patrol", hasVideo: true, isCall: isCall, abilities: abilities,
                position: lasts ? PageMedia.Position(seconds: 20, length: 100, rate: 0, told: .now) : nil)
        }

        /// A film that floats, because its tab was left.
        private func float(_ media: PageMedia? = nil) throws -> (FloatingVideo, TabID, PlayingPage) {
            let (film, page) = try open(media ?? self.media())
            try open(nil)
            return (try #require(player.floating), film, page)
        }

        /// Of the page, what the Dock and the menu bar leave free.
        private var free: CGRect {
            (window.stage.freeOnScreen ?? .zero).intersection((window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite)
        }

        /// The pointer comes, and the buttons wait for however long a slow Mac needs to read them.
        private func hold(_ video: FloatingVideo) {
            video.patience = .seconds(600)
            video.use(true)
        }

        private func names(_ video: FloatingVideo) async throws -> [String] {
            let content = try #require(video.window.contentView)
            return await AccessibilityTree.settled(content).names("Button")
        }

        private func event(
            _ type: NSEvent.EventType, on video: FloatingVideo, at place: CGPoint, _ time: Double
        ) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: video.window.convertPoint(fromScreen: place), modifierFlags: [], timestamp: time,
                    windowNumber: video.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }

        @discardableResult private func press(_ video: FloatingVideo, at place: CGPoint) throws -> FloatingHandleView {
            video.window.contentView?.layoutSubtreeIfNeeded()
            let handle = try #require(find(FloatingHandleView.self, in: video.window.contentView))
            handle.mouseDown(with: try event(.leftMouseDown, on: video, at: place, 1))
            return handle
        }

        /// The hand on the video, from place to place on the screen.
        private func drag(_ video: FloatingVideo, from start: CGPoint, to end: CGPoint) throws {
            let handle = try press(video, at: start)
            handle.mouseDragged(with: try event(.leftMouseDragged, on: video, at: end, 2))
            // It stood still before it let go.
            handle.mouseUp(with: try event(.leftMouseUp, on: video, at: end, 3))
        }

        private func find<View: NSView>(_ kind: View.Type, in view: NSView?) -> View? {
            guard let view else { return nil }
            if let found = view as? View { return found }
            return view.subviews.lazy.compactMap { find(kind, in: $0) }.first
        }

        // MARK: Where it stands

        @Test func `it stands in the lower right corner of the page, in the shape of its video`() throws {
            defer { window.close() }
            let (video, _, page) = try float()
            let frame = video.window.frame
            #expect(
                frame.maxX == free.maxX - FloatingPlace.margin && frame.minY == free.minY + FloatingPlace.margin,
                "\(frame) in \(free)")
            #expect(abs(frame.width / frame.height - 16 / 9) < 0.02)
            // The next video of a list is one for a phone.
            page.film = CGSize(width: 1080, height: 1920)
            page.media(.float)
            let tall = video.window.frame
            #expect(player.floating === video && abs(tall.width / tall.height - 9 / 16) < 0.02)
            #expect(tall.maxX == frame.maxX && tall.minY == frame.minY, "\(tall) and \(frame) in \(free)")
        }

        @Test func `it goes along with its window`() throws {
            defer { window.close() }
            let (video, _, _) = try float()
            let start = video.window.frame
            // From wherever macOS put it, also on a screen that is smaller than the window: there the video keeps to the screen.
            for step in [CGPoint(x: -30, y: 20), CGPoint(x: -260, y: 60)] {
                let before = video.window.frame, room = free
                window.setFrameOrigin(CGPoint(x: window.frame.minX + step.x, y: window.frame.minY + step.y))
                let (moved, now) = (free, video.window.frame)
                #expect(now == before.offsetBy(dx: moved.maxX - room.maxX, dy: moved.minY - room.minY), "\(moved), \(now)")
            }
            #expect(video.window.frame.minX < start.minX, "it did move")
        }

        @Test func `it finds the corner it is let go near, and stands there the next time too`() throws {
            defer { window.close() }
            let (video, film, _) = try float()
            let start = CGPoint(x: video.window.frame.midX, y: video.window.frame.midY), size = video.window.frame.size
            let corner = CGPoint(x: free.minX + size.width / 2 + 40, y: free.minY + size.height / 2 + 30)
            try drag(video, from: start, to: corner)
            let end = CGPoint(x: free.minX + FloatingPlace.margin, y: free.minY + FloatingPlace.margin)
            #expect(video.window.frame.origin == end)
            shell.store.select(film, from: .keyboard)
            #expect(player.floating == nil)
            try open(nil)
            #expect(player.floating?.window.frame.origin == end)
        }

        @Test func `pulled at a corner it keeps its shape, and the size is remembered`() throws {
            defer { window.close() }
            let (video, _, _) = try float()
            let frame = video.window.frame
            let corner = CGPoint(x: frame.minX + 2, y: frame.maxY - 2)
            try drag(video, from: corner, to: CGPoint(x: corner.x - 96, y: corner.y))
            let now = video.window.frame
            #expect(abs(now.width - frame.width - 96) <= 2 && abs(now.width / now.height - 16 / 9) < 0.02)
            #expect(now.maxX == frame.maxX && now.minY == frame.minY)
            #expect(abs(Preferences.floatingPlace.side - (now.width * now.height).squareRoot()) < 0.01)
        }

        // MARK: Its buttons

        @Test func `at rest it is only the video, and with the pointer on it there are its buttons`() async throws {
            defer { window.close() }
            let (video, _, _) = try float()
            #expect(try await names(video).isEmpty)
            hold(video)
            #expect(
                Set(try await names(video)) == [
                    "Back to Tab", "Close", "Back 10 Seconds", "Pause", "Forward 10 Seconds", "Mute",
                ])
            video.patience = .milliseconds(50)
            video.use(true)
            try await until("the buttons to go when nothing moves") { !video.isUsed }
        }

        @Test func `a live stream has no line and no ten seconds`() async throws {
            defer { window.close() }
            let (video, _, _) = try float(media(lasts: false))
            hold(video)
            #expect(Set(try await names(video)) == ["Back to Tab", "Close", "Pause", "Mute"])
        }

        @Test func `a call has its microphone, its camera and its end`() async throws {
            defer { window.close() }
            let (call, page) = try open(media([.microphone, .camera, .hangUp, .float], isCall: true, lasts: false))
            player.toggleFloating(call)
            let video = try #require(player.floating)
            hold(video)
            #expect(
                Set(try await names(video)) == [
                    "Back to Tab", "Close", page.media?.microphoneIsOn == true ? "Turn Microphone Off" : "Turn Microphone On",
                    page.media?.cameraIsOn == true ? "Turn Camera Off" : "Turn Camera On", "Leave the Call",
                ])
        }

        @Test func `one click pauses, and two go back without a pause`() async throws {
            defer { window.close() }
            let (video, film, page) = try float()
            video.clicked(1)
            try await until("the pause") { page.asked.last == .pause }
            video.clicked(1)
            try await until("the video to go on") { page.asked.last == .play }
            let before = page.asked.count
            video.clicked(1)
            video.clicked(2)
            #expect(shell.store.activeID == film && player.floating == nil)
            try await Task.sleep(for: .milliseconds(300))
            #expect(Array(page.asked.dropFirst(before)) == [.land], "neither paused nor played")
        }

        @Test func `it can be used with the keyboard`() throws {
            defer { window.close() }
            let (video, film, page) = try float()
            page.captions = PageCaptions()
            for (key, action) in [(" ", PageMediaAction.pause), ("\u{F702}", .step(by: -10)), ("\u{F703}", .step(by: 10))] {
                video.window.keyDown(with: AIOffTests.press(key, []))
                #expect(page.asked.last == action)
            }
            video.window.keyDown(with: AIOffTests.press("m", []))
            #expect(shell.store.isMuted(film))
            video.window.keyDown(with: AIOffTests.press("c", []))
            #expect(page.captions?.isOn == true && video.captions?.isOn == true)
            video.window.keyDown(with: AIOffTests.press("\r", []))
            #expect(shell.store.activeID == film && player.floating == nil)
        }

        @Test func `subtitles are seen while nobody uses it`() async throws {
            defer { window.close() }
            let (video, _, page) = try float()
            page.captions = PageCaptions(isOn: true, words: "The tide comes twice a day.")
            let content = try #require(video.window.contentView)
            try await until("the words") {
                await AccessibilityTree.settled(content).items.contains { ($0.name + $0.value).contains("twice a day") }
            }
            #expect(!video.isUsed)
        }

        // MARK: Coming and going

        @Test func `a video floats without leaving its tab, and goes back the same way`() throws {
            defer { window.close() }
            let (film, page) = try open(media())
            #expect(shell.isAvailable(.floatVideo))
            shell.perform(.floatVideo, from: .keyboard)
            #expect(player.floating?.id == film && shell.store.activeID == film)
            shell.perform(.floatVideo, from: .keyboard)
            #expect(player.floating == nil && page.asked == [.float, .land])
            try open(nil)
            shell.store.select(film, from: .keyboard)
            page.media = PageMedia(title: "Only a song")
            #expect(!shell.isAvailable(.floatVideo))
        }

        @Test func `it goes back also between two videos, when nothing plays for a moment`() throws {
            defer { window.close() }
            let (video, film, page) = try float()
            page.media = nil
            #expect(player.floating === video, "its window waits for the next one")
            shell.store.select(film, from: .keyboard)
            #expect(player.floating == nil && page.floating == nil)
        }

        @Test func `left between an ad and its video it floats a moment later`() async throws {
            defer { window.close() }
            let (film, page) = try open(media())
            page.canFloatNow = false
            try open(nil)
            #expect(player.floating == nil)
            page.canFloatNow = true
            try await until("the window") { player.floating?.id == film }
        }

        @Test func `a page that ends it by itself may float again`() throws {
            defer { window.close() }
            let (_, film, page) = try float()
            page.media(.land)
            #expect(player.floating == nil)
            shell.store.select(film, from: .keyboard)
            try open(nil)
            #expect(player.floating?.id == film)
        }

        @Test func `a closed tab and a closed window take it with them`() throws {
            let (video, film, _) = try float()
            shell.store.close(film, from: .keyboard)
            #expect(player.floating == nil)
            let (second, _, _) = try float()
            window.close()
            shell.shutDown()
            #expect(video.window.ignoresMouseEvents)
            #expect(second.window.ignoresMouseEvents && player.floating == nil)
        }

        /// A movement that is turned around goes on from where it is.
        @Test func `a glide can be caught on its way`() async throws {
            defer { window.close() }
            shell.motion.override(.full)
            let (video, _, _) = try float()
            let start = video.window.frame
            try await until("it to move") { video.window.frame != start }
            try press(video, at: CGPoint(x: video.window.frame.midX, y: video.window.frame.midY))
            let caught = video.window.frame
            // On a slow Mac the new tab is laid out only now. It leaves the video in the hand.
            video.follow()
            try await Task.sleep(for: .milliseconds(120))
            #expect(video.window.frame == caught)
        }

        @Test func `a new tab is seen to come once, and going back to it is not`() throws {
            defer { window.close() }
            shell.motion.override(.full)
            let (text, _) = try open(nil)
            let before = shell.newTabs, fresh = shell.store.openNewTab(from: .keyboard)
            #expect(shell.newTabs == before + 1)
            shell.store.select(text, from: .keyboard)
            shell.store.select(fresh, from: .keyboard)
            #expect(shell.newTabs == before + 1)
        }
    }
}
