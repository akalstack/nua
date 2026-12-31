import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// What stands below the input of a new tab.
    @Suite struct StartFeatureTests {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
        }

        @Test func `skills open in the input of the same tab, and the rest where it always is`() async throws {
            try await until("every feature") { shell.startShortcuts == StartShortcuts.usual.all }
            let tab = shell.store.activeID
            shell.open(.skills)
            #expect(shell.picker.kind == .skills && shell.store.activeID == tab)
            shell.open(.skills)
            #expect(!shell.picker.isOpen, "a second click closes it")
            shell.open(.tasks)
            #expect(shell.isListOpen)
            shell.open(.gallery)
            try await until("the Gallery") { shell.store.activePage?.url?.isOwnPage == true }
        }

        @Test func `the logo stands still, also when its window gets the keyboard`() async throws {
            func logos(_ view: NSView) -> [LogoLayerView] {
                (view as? LogoLayerView).map { [$0] } ?? view.subviews.flatMap(logos)
            }
            let content = try #require(window.contentView)
            try await until("the logo") { !logos(content).isEmpty }
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(logos(content).allSatisfy { $0.motion == .still && !$0.isPlaying })
        }

        @Test func `the logo stands out only where it is large and asked to`() async throws {
            func height(_ side: CGFloat, isRaised: Bool) -> CGFloat {
                let logo = LogoLayerView(frame: NSRect(x: 0, y: 0, width: side, height: side))
                logo.isRaised = isRaised
                logo.layoutSubtreeIfNeeded()
                return logo.height
            }
            #expect(height(132, isRaised: true) == 1, "on the first page of setup")
            #expect(height(44, isRaised: true) == 0, "on its other pages")
            #expect(height(16, isRaised: true) == 0)
            #expect(height(132, isRaised: false) == 0)
        }

        private func pictures(_ view: NSView) -> [FeaturePictureView] {
            (view as? FeaturePictureView).map { [$0] } ?? view.subviews.flatMap(pictures)
        }

        @Test func `each feature has a picture that moves once, and not at all with Reduce Motion`() async throws {
            try await until("every feature") { shell.startShortcuts == StartShortcuts.usual.all }
            let content = try #require(window.contentView)
            try await until("the pictures") { Set(pictures(content).map(\.drawing)) == [.skills, .routines, .tasks, .gallery] }
            #expect(pictures(content).allSatisfy { !$0.isPlaying }, "nothing moves by itself")
            for picture in pictures(content) {
                picture.isLit = false
                picture.isStill = true
                picture.isLit = true
                #expect(!picture.isPlaying)
            }
        }

        @Test(arguments: [false, true]) func `all pictures are equally high and stand on one line`(_ isInPixels: Bool) throws {
            let side = Int(FeaturePictureView.side)
            for drawing in FeaturePictureView.Drawing.allCases {
                let picture = FeaturePictureView(drawing, isInPixels: isInPixels)
                picture.layoutSubtreeIfNeeded()
                picture.updateLayer()
                var pixels = [UInt8](repeating: 0, count: side * side * 4)
                pixels.withUnsafeMutableBytes { bytes in
                    let page = CGContext(
                        data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    page.translateBy(x: 0, y: CGFloat(side))
                    page.scaleBy(x: 1, y: -1)
                    picture.canvas.render(in: page)
                }
                // More than the shadow.
                let rows = (0..<side).filter { y in (0..<side).contains { pixels[(y * side + $0) * 4 + 3] > 40 } }
                let top = try #require(rows.first), bottom = try #require(rows.last) + 1
                #expect((3...7).contains(top) && (41...46).contains(bottom), "\(drawing) from \(top) to \(bottom)")
            }
        }

        @Test func `a hand that trembles did not leave, and one that went away did`() {
            var rest = PictureRest()
            rest.pointerCameOrWent(at: .zero)
            #expect(!rest.isResting, "nobody clicked")
            rest.click(at: CGPoint(x: 100, y: 100))
            rest.pointerCameOrWent(at: CGPoint(x: 102, y: 99))
            #expect(rest.isResting)
            rest.pointerCameOrWent(at: CGPoint(x: 100, y: 180))
            #expect(!rest.isResting)
        }

        private var chosen: [StartShortcut] { shell.space.look.look.newTab.shortcuts.all }

        @Test func `what is chosen stands on the page, and hiding keeps it, with Undo`() async throws {
            shell.changeShortcuts { $0 = StartShortcuts([.history, .chat, .passwords]) }
            let content = try #require(window.contentView)
            try await until("the three") { Set(pictures(content).map(\.drawing)) == [.history, .chat, .passwords] }
            shell.hideShortcuts()
            #expect(shell.notice?.text == "Shortcuts are hidden. Customize brings them back")
            try await until("nothing below the input") { pictures(content).isEmpty }
            #expect(chosen == [.history, .chat, .passwords])
            try #require(shell.notice?.action).run()
            try await until("all of them again") { pictures(content).count == 3 }
            #expect(shell.notice == nil)
        }

        @Test func `removing the last one hides the row and keeps it`() throws {
            shell.changeShortcuts { $0 = StartShortcuts([.history, .chat]) }
            shell.removeShortcut(.history)
            #expect(chosen == [.chat] && shell.notice?.text == "“History” was removed")
            shell.removeShortcut(.chat)
            #expect(chosen == [.chat] && !shell.space.look.look.newTab.showsShortcuts)
        }

        @Test func `without AI the places of the others are kept, also when one is moved`() async throws {
            try await until("every feature") { shell.startShortcuts == StartShortcuts.usual.all }
            shell.changeShortcuts { $0 = StartShortcuts([.history, .tasks, .downloads]) }
            shell.ai.set(.none)
            #expect(shell.startShortcuts == [.history, .downloads])
            shell.moveShortcut(.downloads, by: -1)
            #expect(chosen == [.downloads, .history, .tasks])
            shell.moveShortcut(.downloads, by: -1)
            #expect(chosen.first == .downloads, "it is the first already")
        }

        @Test func `a macro stands there with its name, and its place is taken by a usual one when it is gone`() async throws {
            let macro = Macro(name: "Read the tide", sites: ["tides.example"], path: "/today")
            shell.space.macros.library.change { $0.save(macro) }
            defer { shell.space.macros.library.change { $0.remove(macro.id) } }
            shell.changeShortcuts { $0.change(.gallery, to: .macro(macro.id.uuidString)) }
            #expect(shell.startShortcuts.contains(.macro(macro.id.uuidString)))
            #expect(shell.title(of: .macro(macro.id.uuidString)) == "Read the tide")
            #expect(shell.ownShortcuts.flatMap(\.all).contains(.macro(macro.id.uuidString)))
            let tab = shell.store.activeID
            shell.open(.macro(macro.id.uuidString))
            #expect(shell.store.activeID == tab && shell.store.activePage?.url?.absoluteString == "https://tides.example/today")
            shell.space.macros.library.change { $0.remove(macro.id) }
            #expect(shell.chosenShortcuts == .usual)
        }

        @Test func `chat asks in this tab, and places open where they always do`() async throws {
            try await until("every feature") { shell.startShortcuts == StartShortcuts.usual.all }
            let tab = shell.store.activeID, count = shell.store.tabs.tabs.count
            shell.open(.chat)
            #expect(shell.store.activeID == tab && shell.store.tabs.tabs.count == count)
            shell.open(.passwords)
            try await until("the passwords") { shell.settingsTab?.model.page == .passwords }
        }

        @Test func `Customize has the same ones, and the standard look leaves them alone`() async throws {
            shell.changeShortcuts { $0 = StartShortcuts([.history, .chat, .downloads]) }
            AccessibilityTree.listen()
            shell.customize(from: .keyboard)
            await window.rest()
            let tree = await AccessibilityTree.settled(try #require(window.contentView))
            #expect(
                tree.has("Button", "Remove History")
                    && ["CheckBox", "Switch"].contains { tree.has($0, "Shortcuts below the input") }, "\(tree.names("CheckBox"))")
            shell.space.look.goBackToOriginal()
            #expect(chosen == [.history, .chat, .downloads] && shell.space.look.isOriginal)
        }

        @Test func `every picture has a version in pixels for Arcade, which shows the same`() async throws {
            shell.changeShortcuts { $0 = StartShortcuts([.history, .bookmarks]) }
            let content = try #require(window.contentView)
            for scene in [ThemeScene.deepSea, .arcade, .rainyDay] {
                shell.space.look.change { $0 = $0.wearing(scene.theme()) }
                try await until("the pictures of \(scene)") {
                    let all = pictures(content)
                    return Set(all.map(\.drawing)) == [.history, .bookmarks]
                        && all.allSatisfy { $0.isInPixels == (scene == .arcade) }
                }
            }
        }

        @Test(arguments: FeaturePictureView.Drawing.allCases, [false, true])
        func `a picture stays inside its place`(drawing: FeaturePictureView.Drawing, isInPixels: Bool) throws {
            let view = FeaturePictureView(drawing, isInPixels: isInPixels)
            window.contentView?.addSubview(view)
            defer { view.removeFromSuperview() }
            view.updateLayer()
            view.layout()
            let layer = try #require(view.layer), picture = try #require(Pixels(of: layer, size: 72, room: 12))
            #expect(picture.share(in: CGRect(x: 12, y: 12, width: 48, height: 48)) > 0.25, "there is something to see")
            #expect(picture.share(outside: CGRect(x: 9, y: 9, width: 54, height: 54)) == 0)
        }

        /// How much of a layer is painted, and where.
        private struct Pixels {
            private let size: Int
            private var alpha: [UInt8]

            init?(of layer: CALayer, size: Int, room: CGFloat) {
                self.size = size
                var bytes = [UInt8](repeating: 0, count: size * size * 4)
                guard
                    let context = CGContext(
                        data: &bytes, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return nil }
                context.translateBy(x: room, y: room)
                layer.render(in: context)
                alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
            }

            private func painted(_ isMeant: (CGPoint) -> Bool) -> (count: Int, all: Int) {
                var count = 0, all = 0
                for index in alpha.indices where isMeant(CGPoint(x: Double(index % size) + 0.5, y: Double(index / size) + 0.5)) {
                    all += 1
                    if alpha[index] > 8 { count += 1 }
                }
                return (count, all)
            }
            func share(in area: CGRect) -> Double {
                let found = painted(area.contains)
                return Double(found.count) / Double(max(1, found.all))
            }
            func share(outside area: CGRect) -> Double { Double(painted { !area.contains($0) }.count) }
        }

        /// What a Mac would say, without touching this one.
        private final class PretendMac {
            var current = "chrome", installed: Set = ["chrome", "selancar"], says = true, asked: [String] = []
            /// How long the question stays open, and how long macOS then goes on saying the old one.
            var answers = Duration.zero, isLate = false
            var now = Date(timeIntervalSinceReferenceDate: 0)
            func system() -> DefaultBrowser.System {
                DefaultBrowser.System(
                    current: { .init(name: self.current.capitalized, id: self.current) },
                    isThere: { self.installed.contains($0) },
                    makeDefault: {
                        self.asked.append($0)
                        try? await Task.sleep(for: self.answers)
                        guard self.says else { return false }
                        let next = $0
                        if self.isLate {
                            Task {
                                try? await Task.sleep(for: .milliseconds(150))
                                self.current = next
                            }
                        } else {
                            self.current = next
                        }
                        return true
                    }, ownID: "selancar")
            }
        }

        @Test func `a week as the default browser ends with one question, and no is no`() async {
            let mac = PretendMac(), browser = DefaultBrowser(mac.system(), now: { mac.now })
            #expect(browser.line == .offer)
            mac.says = false
            await browser.tryForAWeek()
            #expect(browser.line == .offer && !browser.offer.isTrying, "macOS asked, and the answer was no")
            mac.says = true
            await browser.tryForAWeek()
            #expect(browser.isMine && browser.line == nil && browser.offer.isTrying)
            mac.now += DefaultBrowserOffer.week
            browser.look()
            #expect(browser.line == .keep(.init(name: "Chrome", id: "chrome")))
            await browser.goBack()
            #expect(mac.current == "chrome" && browser.line == nil && mac.asked == ["selancar", "selancar", "chrome"])
        }

        /// The owner on 2026-12-29: "single click make default show the dialog twice on macos".
        @Test func `one click asks once, whatever is pressed below the question and however late macOS is`() async {
            let mac = PretendMac(), browser = DefaultBrowser(mac.system(), now: { mac.now })
            (mac.says, mac.answers) = (false, .milliseconds(100))
            async let first: Void = browser.ask()
            async let second: Void = browser.ask()
            async let third: Void = browser.tryForAWeek()
            _ = await (first, second, third)
            #expect(mac.asked == ["selancar"] && !browser.isMine)
            (mac.says, mac.isLate) = (true, true)
            await browser.ask()
            #expect(mac.asked == ["selancar", "selancar"] && browser.isMine && browser.line == nil)
        }

        @Test func `pins chosen in setup are in the picture at once and in the window at its end`() throws {
            let setup = SetupModel(shell: shell), sites = Array(KnownSite.all.prefix(3))
            #expect(setup.steps.contains(.pins) && setup.pins.isEmpty, "none is chosen for them")
            for site in sites { setup.toggle(site) }
            setup.toggle(sites[1])
            #expect(setup.tiles == [sites[0].name, sites[2].name])
            shell.space.search.choose(.ecosia)
            setup.leave()
            #expect(shell.store.tabs.pinned.map(\.url) == [sites[0].url, sites[2].url])
            #expect(shell.store.tabs.pinned.allSatisfy { shell.store.models[$0.id]?.page == nil }, "they sleep")
            #expect(!SetupModel(shell: shell).steps.contains(.pins), "who has some is not asked")
        }

        @Test(arguments: [CGSize(width: 1000, height: 640), CGSize(width: 1440, height: 900), CGSize(width: 2400, height: 1300)])
        func `the picture of the window runs off the right edge and has its shape`(size: CGSize) {
            let picture = SetupView.picture(in: size)
            #expect(picture.maxX > size.width && picture.minX > 376 && picture.minY > 0 && picture.maxY < size.height)
            #expect(abs(picture.width / picture.height - size.width / size.height) < 0.001)
        }

        @Test func `a test can never change the default browser of this Mac`() async {
            let before = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            #expect(AppFolders.isApart && DefaultBrowser.System.mac.current() == nil && DefaultBrowser.shared.line == nil)
            await DefaultBrowser.shared.ask()
            #expect(NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) == before)
        }

        @Test func `without AI nothing below the input needs it`() async throws {
            try await until("every feature") { shell.startShortcuts == StartShortcuts.usual.all }
            shell.ai.set(.none)
            #expect(!shell.startShortcuts.contains(.skills) && !shell.startShortcuts.contains(.tasks))
            #expect(!shell.startShortcuts.contains(.routines))
        }
    }
}
