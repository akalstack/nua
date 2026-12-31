import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

/// The still speaker on a tab: a click on it is for the sound, and one beside it is for the tab.
extension AppTests {
    @Suite struct SoundMarkTests {
        private let engine = MediaEngine()
        private let shell: ShellModel
        private let window: BrowserWindow
        private let pointer: RealPointer
        private var store: BrowserStore { shell.store }

        init() {
            (shell, window) = testWindow(engine: engine)
            pointer = RealPointer(in: window)
        }

        /// A tab that plays, behind one that is in view.
        @discardableResult private func play(_ media: PageMedia = PageMedia(title: "Low Tide")) throws -> (TabID, PlayingPage) {
            let id = store.open(try #require(URL(string: "https://waves.example/\(engine.pages.count)")), from: .keyboard)
            let page = try #require(store.models[id]?.page?.engine as? PlayingPage)
            page.media = media
            page.state.isPlaying = true
            page.delegate?.pageDidChange(page)
            return (id, page)
        }
        private func quiet() throws -> TabID {
            store.open(try #require(URL(string: "https://quiet.example/")), from: .keyboard)
        }

        private func frame(_ id: TabID) throws -> CGRect {
            let list = window.stage.tabs.frame
            let frame = try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[id])
            return frame.offsetBy(dx: list.minX, dy: list.minY)
        }
        /// At the lower right of the icon, or at its left.
        private func corner(_ id: TabID, isLeft: Bool = false) throws -> CGPoint {
            let tab = try frame(id)
            return CGPoint(x: tab.midX + (isLeft ? -12 : 12), y: tab.midY + 8)
        }
        private func besideCross(_ id: TabID) throws -> CGPoint {
            let tab = try frame(id)
            return CGPoint(x: tab.maxX - 6 - RowButton.size * 1.5, y: tab.midY)
        }

        /// Where the mark is while the pointer is elsewhere, and the cross while it is here.
        private func end(_ id: TabID) throws -> CGPoint {
            let tab = try frame(id)
            return CGPoint(x: tab.maxX - 9 - RowButton.size / 2, y: tab.midY)
        }

        private func event(_ type: NSEvent.EventType, _ place: CGPoint) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: place.x, y: window.contentView!.bounds.height - place.y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1))
        }
        private func click(_ place: CGPoint) async throws {
            await pointer.move(to: place)
            pointer.mouse(.leftMouseDown, place)
            // Nobody lets go in the same moment, and SwiftUI does not count that as a click.
            try await Task.sleep(for: .milliseconds(30))
            pointer.mouse(.leftMouseUp, place)
            await window.rest()
        }
        private func menu(_ place: CGPoint) throws -> NSMenu {
            let click = try event(.rightMouseDown, place)
            var view = window.contentView.flatMap { $0.hitTest($0.superview!.convert(click.locationInWindow, from: nil)) }
            while let next = view {
                if let menu = next.menu(for: click) { return menu }
                view = next.superview
            }
            throw Missing()
        }
        private struct Missing: Error {}

        @Test(arguments: TabLayout.allCases)
        func `a click on the mark mutes, one more turns the sound on, and the tab in view stays`(_ layout: TabLayout) async throws
        {
            shell.look.set(layout)
            let (song, _) = try play(), other = try quiet()
            await window.rest()
            try await click(try besideCross(song))
            #expect(store.isMuted(song) && store.activeID == other)
            try await click(try besideCross(song))
            #expect(!store.isMuted(song) && store.activeID == other)
        }

        /// As in Chrome: the owner on 2026-12-29.
        @Test func `it stands at the end of the tab, and who aims at it there does not close the tab`() async throws {
            shell.look.set(TabLayout.vertical)
            let (song, _) = try play(), other = try quiet()
            await window.rest()
            try await click(try end(song))
            #expect(store.isMuted(song) && store.tabs[song] != nil && store.activeID == other)
            // By now the cross can be seen there.
            try await Task.sleep(for: .milliseconds(350))
            try await click(try end(song))
            #expect(store.tabs[song] == nil)
        }

        @Test(arguments: TabLayout.allCases)
        func `a pinned tab has it at the corner of its icon, and the rest of the tile opens the tab`(_ layout: TabLayout)
            async throws
        {
            shell.look.set(layout)
            let (song, _) = try play(), other = try quiet()
            store.setPinned(true, [song], from: .keyboard)
            await window.rest()
            try await click(try corner(song))
            #expect(store.isMuted(song) && store.activeID == other)
            try await click(try corner(song))
            #expect(!store.isMuted(song) && store.activeID == other)
            let tab = try frame(song)
            try await click(CGPoint(x: tab.midX - 6, y: tab.midY - 4))
            #expect(store.activeID == song && !store.isMuted(song))
        }

        @Test func `a narrow tab has it at the left of its icon, clear of the cross`() async throws {
            shell.look.set(TabLayout.horizontal)
            let (song, _) = try play()
            for _ in 0..<24 { _ = try quiet() }
            let active = store.activeID
            await window.rest()
            #expect(try frame(song).width <= 72)
            try await click(try corner(song, isLeft: true))
            #expect(store.isMuted(song) && store.activeID == active)
        }

        @Test func `its menu has only what works for that tab`() async throws {
            let (song, _) = try play()
            // It would float by itself again.
            shell.look.setFloatsVideos(false)
            let film = PageMedia(title: "Dawn patrol", hasVideo: true, abilities: [.play, .float])
            let (video, _) = try play(film)
            _ = try quiet()
            await window.rest()
            func words(_ id: TabID) throws -> [String] {
                let menu = try menu(try end(id))
                menu.update()
                return menu.items.filter { !$0.isSeparatorItem }.map(\.title)
            }
            #expect(try words(song) == ["Mute", "Pause", "Mute Other Tabs"])
            #expect(try words(video) == ["Mute", "Pause", "Float", "Mute Other Tabs"])
            store.muteOthers(beside: song)
            #expect(store.isMuted(video) && !store.isMuted(song))
            await window.rest()
            #expect(try words(song) == ["Mute", "Pause"])
            let muted = try words(video)
            #expect(muted == ["Turn On Sound", "Pause", "Float", "Mute Other Tabs"], "\(muted)")
        }

        /// These windows take every click, so the view is asked in one that does not.
        @Test func `the first click counts, also when it brings the window forward`() throws {
            let (song, _) = try play()
            func takes(_ view: some View) throws -> Bool {
                let host = NSHostingView(rootView: view.frame(width: 60, height: 60).environment(shell.motion))
                let plain = NSWindow(
                    contentRect: CGRect(x: 0, y: 0, width: 60, height: 60), styleMask: .titled, backing: .buffered, defer: false)
                plain.isReleasedWhenClosed = false
                plain.contentView = host
                host.layoutSubtreeIfNeeded()
                defer { plain.close() }
                let click = NSEvent.mouseEvent(
                    with: .leftMouseDown, location: CGPoint(x: 30, y: 30), modifierFlags: [], timestamp: 1,
                    windowNumber: plain.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                return host.acceptsFirstMouse(for: try #require(click))
            }
            #expect(try takes(SoundMark(shell: shell, id: song)))
            #expect(try takes(MediaButton(shell: shell)))
            let item = try #require(shell.media.items[song])
            #expect(try takes(MediaRow(shell: shell, item: item, isOpen: false, hangs: false)), "its name, which goes to the tab")
            #expect(try !takes(Text("Low Tide")), "what is no button lets it bring the window forward")
        }

        /// The owner on 2026-12-27: "make icon of music static".
        @Test func `nothing on a tab that plays moves`() async throws {
            shell.motion.override(.full)
            let (song, _) = try play()
            _ = try quiet()
            store.setPinned(true, [song], from: .keyboard)
            await window.rest()
            func moving(_ layer: CALayer) -> [String] {
                (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap(moving)
            }
            #expect(moving(try #require(window.stage.tabs.layer)).isEmpty)
        }

        @Test func `the button of the player is crossed out only when all of it is muted`() throws {
            let (one, _) = try play(), (two, _) = try play()
            _ = try quiet()
            #expect(!shell.media.isMuted)
            store.setMuted(true, one)
            #expect(!shell.media.isMuted)
            store.setMuted(true, two)
            #expect(shell.media.isMuted)
        }
    }
}
