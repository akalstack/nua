import AppKit
import PictureMaths
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Every movement of the window, judged by pictures of it. They are taken as quickly as the Mac can, so nothing else runs
/// beside these.
extension AppTests {
    @Suite struct MotionFilmTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
            shell.motion.slowness = Film.slowness
        }

        // MARK: Nothing flashes

        /// Nothing gets darker or lighter than it was before and will be after. And since the window server can draw a moment just
        /// before an animation begins, about once in twenty times, each one shows its beginning then and not its end.
        @Test(arguments: TabLayout.allCases) func `no movement flashes`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            var moving = 0
            func look(_ name: String, _ move: () -> Void) async throws {
                let film = try await Film.take(of: window, seconds: 0.45) {
                    move()
                    for (owner, animation) in animations() {
                        moving += 1
                        #expect(animation.fillMode == .backwards || animation.fillMode == .both, "\(name): \(owner)")
                    }
                }
                #expect(film.pictures.count > 12, "\(name)")
                expectNoFlash(film, tabGlides: tabs == .horizontal && name == "\(Move.newTab), back", name)
                await window.rest()
            }
            for move in Move.allCases {
                try await look("\(move)") { move.there(shell, others) }
                try await look("\(move), back") { move.back(shell) }
            }
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            try await look("a page of two closes") { shell.closeTabs([others[1]], from: .pointer) }
            #expect(moving > 40)
        }

        /// When the open tab on top closes, the one that is open then glides to its place, light over a dark row. It passes
        /// where it was dark before and will be dark again, and that is no flash. What has to be true there: at each moment
        /// one tab is open.
        private func expectNoFlash(
            _ film: Film, tabGlides: Bool, _ name: String, at place: SourceLocation = #_sourceLocation
        ) {
            let row = CGRect(x: 0, y: 0, width: window.frame.width, height: ShellLayout.tabRow)
            let flashes = film.coarse(5).flashes(without: tabGlides ? [row] : [], tolerance: 0.25)
            #expect(flashes == [], "\(name)", sourceLocation: place)
            if tabGlides { #expect(film.withoutOpenTab == [], "\(name)", sourceLocation: place) }
        }

        /// What moves inside a surface: the rows of the list, notices and cards on the page.
        @Test(arguments: TabLayout.allCases) func `rows, notices and cards come and go without a flash`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            var ids: [TabID] = []
            for name in ["bay", "cove", "dune", "mole", "pier"] { ids.append(await page(name)) }
            let group = [ids[1], ids[2]]
            let steps: [(String, () -> Void)] = [
                ("a tab opens", { _ = store.open(URL(string: "https://a.example/new")!, from: .pointer) }),
                ("it closes", { store.close(store.activeID!, from: .pointer) }),
                ("a tab is pinned", { store.setPinned(true, [ids[0]], from: .pointer) }),
                ("it goes back", { store.setPinned(false, [ids[0]], from: .pointer) }),
                ("tabs become a group", { store.arrange { $0.group(group, name: "Sea") } }),
                ("the group folds", { shell.perform(.foldGroup, from: .pointer) }),
                ("the group opens", { shell.perform(.foldGroup, from: .pointer) }),
                ("the whole list with a group folds", { shell.perform(.foldTabs, from: .pointer) }),
                ("the whole list with a group opens", { shell.perform(.foldTabs, from: .pointer) }),
                ("the group goes", { shell.perform(.ungroupTabs, from: .pointer) }),
                (
                    "tabs go to Earlier",
                    { store.arrange { $0.sweep(olderThan: 60, now: .now + 3600, keeping: Set(ids.prefix(3))) } }
                ),
                ("Earlier opens", { store.toggleEarlier(from: .pointer) }),
                ("Earlier closes", { store.toggleEarlier(from: .pointer) }),
                ("a notice", { shell.notify(Notice(text: "Copied")) }),
                ("another notice", { shell.notify(Notice(text: "Saved to Downloads")) }),
                ("a site asks", { Task { _ = await shell.ask(store.activeID!, [.camera], "a.example") } }),
                ("it is answered", { shell.question.map { shell.answer($0, false) } }),
            ]
            // On top there is no heading that could fold it.
            for (name, step) in steps where tabs == .vertical || !name.contains("whole list") {
                if name.contains("group") { store.select(group[0], from: .keyboard) }
                await window.rest()
                let fine = try await Film.take(of: window, seconds: 0.5, step)
                #expect(fine.pictures.count > 12, "\(name)")
                let (before, after) = try (#require(fine.pictures.first), #require(fine.pictures.last))
                let changed = fine.area { Film.difference(before.squares[$0], after.squares[$0]) > 0.02 }
                #expect(changed.count > 2, "\(name): something happened")
                expectNoFlash(fine, tabGlides: tabs == .horizontal && name == "it closes", name)
                #expect(tabs == .vertical || fine.withoutOpenTab == [], "\(name)")
            }
        }

        /// Pages as they are out there, in the system's engine. A page that changes its size shows only what it showed before
        /// or shows afterwards.
        @Test(arguments: ["fixed", "centered", "wide", "dark", "typing"])
        func `a real page changes its size without a flash`(_ kind: String) async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            defer { window.close() }
            shell.motion.override(.full)
            shell.ai.set(.all)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[id]?.page?.engine as? any PageActions)
            let style =
                switch kind {
                case "fixed": "header { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: #246 }"
                case "centered": "main { width: 480px; margin: 0 auto; background: #dde }"
                case "wide": "main { width: 1700px; background: linear-gradient(90deg, #cde, #89a) }"
                case "dark": "body { background: #111; color: #ddd }"
                default: "textarea { width: 60%; height: 300px }"
                }
            _ = try await page.run(
                """
                document.head.innerHTML = `<style>body { margin: 0; font: 16px sans-serif } ${style}</style>`;
                const words = i => `Wave ${i} breaks on the reef. `.repeat(14);
                document.body.innerHTML = `<header></header><main><textarea>Tide</textarea>`
                    + Array.from({ length: 90 }, (_, i) => `<p>${words(i)}</p>`).join('') + `</main>`;
                if (style.includes('textarea')) document.querySelector('textarea').focus(); else scrollTo(0, 700);
                return '';
                """, ["style": style])
            await window.rest()
            for _ in 0..<2 {
                for (name, move) in [
                    ("panel", { shell.toggleAssistant(from: .pointer) }), ("sidebar", { shell.toggleSidebar(from: .pointer) }),
                ] {
                    let film = try await Film.take(of: window, seconds: 0.7, move).coarse(5)
                    #expect(film.pictures.count > 12)
                    // With the sidebar the white margin beside a centered text glides past, which is no flash.
                    if kind != "centered" || name == "panel" {
                        #expect(film.flashes(tolerance: 0.25) == [], "\(kind), \(name)")
                    }
                    await window.rest()
                }
            }
        }

        /// Pressed again halfway, everything goes back from where it is.
        @Test func `every movement can be turned around on its way`() async throws {
            shell.look.set(.right)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            /// Where each surface is on the screen now.
            func places() -> [ObjectIdentifier: CGRect] {
                CATransaction.flush()
                let shown = window.stage.subviews.filter { !$0.isHidden && $0.alphaValue > 0 }
                return Dictionary(
                    uniqueKeysWithValues: shown.compactMap { view in
                        view.layer?.presentation().map { (ObjectIdentifier(view), $0.frame) }
                    })
            }
            /// What is on its way. The toolbar and the line to pull have their new place at once, as the page has.
            func onTheirWay() -> Set<ObjectIdentifier> {
                Set(
                    window.stage.subviews.filter {
                        $0.layer?.animationKeys()?.contains { $0.hasPrefix("selancar.") } == true
                    }.map(ObjectIdentifier.init))
            }
            for move in Move.allCases {
                let start = layout
                move.there(shell, others)
                try await Task.sleep(for: .milliseconds(80))
                let moving = onTheirWay(), looked = CACurrentMediaTime(), before = places()
                move.back(shell)
                let after = places(), passed = CACurrentMediaTime() - looked
                // Until it is turned around it goes on, and a slow Mac takes a while for that: a surface makes a twelfth of its
                // way in 7 ms at most. The 60 points below are one picture more, because where it was can be as old as that.
                let onItsWay = 400 * passed * 12
                for (view, now) in after where moving.contains(view) {
                    guard let old = before[view] else { continue }
                    let jump = max(abs(now.midX - old.midX), abs(now.midY - old.midY))
                    // Another tab is simply there, see below.
                    #expect(jump < 60 + onItsWay || move == .newTab, "\(move), \(passed) s: \(old) to \(now)")
                }
                await window.rest()
                // Without the new page or the pages beside each other, another one can be in view.
                #expect(layout == start || move == .split || move == .newTab, "\(move)")
                func running() -> [String] {
                    animations().filter { $1.repeatCount > 0 || $1.beginTime + $1.duration > CACurrentMediaTime() }.map(\.name)
                }
                try await until("nothing to move after \(move)", sees: running) { running().isEmpty }
            }
        }

        // MARK: Between a page and the full chat

        /// How far things are from the window's left side, at many moments of a movement.
        private func watch(_ move: () -> Void) async -> [[String: CGRect]] {
            var seen: [[String: CGRect]] = []
            move()
            let start = ContinuousClock.now
            while start.duration(to: .now) < .milliseconds(240) * shell.motion.slowness {
                CATransaction.flush()
                seen.append(window.stage.framesOnScreen)
                try? await Task.sleep(for: .milliseconds(8))
            }
            return seen
        }

        /// The person said that everything moved at once in different directions. Now the page stays, the edge goes one way, and
        /// the input goes with it.
        @Test(arguments: TabLayout.allCases) func `between a page and the full chat only the edge moves`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            await pageAndChat()
            // So that a slow Mac also sees many moments of it.
            shell.motion.isSlow = true
            let page = window.stage.pages.frameOnScreenOfActive, layouts = PageHostView.layoutCount
            let panel = layout.assistantPanel, host = host
            for isFull in [true, false] {
                let seen = await watch { isFull ? shell.showFullChat(from: .pointer) : shell.showPage(from: .pointer) }
                #expect(seen.count > 8)
                var last: CGFloat = isFull ? .infinity : -.infinity
                for now in seen {
                    let chat = try #require(now["chat"]), input = try #require(now["input"])
                    #expect(now["page"] == page, "the page stands still")
                    #expect(!host.isHidden)
                    #expect(isFull ? chat.minX <= last + 0.5 : chat.minX >= last - 0.5, "one way, and no bounce")
                    #expect(abs(chat.maxX - panel.maxX) < 1, "only its left edge moves")
                    #expect(input.minX >= chat.minX, "the input is on the chat")
                    last = chat.minX
                }
                #expect(seen.contains { ($0["chat"]?.minX ?? 0) > page.minX + 20 && ($0["chat"]?.minX ?? 0) < panel.minX - 20 })
                await window.rest()
                #expect(host.isHidden == isFull)
            }
            #expect(PageHostView.layoutCount == layouts, "the page is never laid out for it")
        }

        @Test func `by keyboard the full chat and the page are there at once`() async throws {
            await pageAndChat()
            for isFull in [true, false] {
                if isFull { shell.showFullChat(from: .keyboard) } else { shell.showPage(from: .keyboard) }
                CATransaction.flush()
                #expect(window.stage.framesOnScreen["chat"] == layout.chat())
                #expect(!animations().contains { $0.animation is CASpringAnimation })
            }
        }

        /// In light and in dark, back and forth, and turned around on its way.
        @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], TabLayout.allCases)
        func `nothing flashes between a page and the full chat`(_ look: NSAppearance.Name, _ tabs: TabLayout) async throws {
            window.appearance = NSAppearance(named: look)
            shell.look.set(tabs)
            await pageAndChat()
            for (name, move) in [
                ("to the chat", { shell.showFullChat(from: .pointer) }), ("to the page", { shell.showPage(from: .pointer) }),
            ] {
                let film = try await Film.take(of: window, seconds: 0.6, move).coarse(5)
                #expect(film.pictures.count > 12)
                // The chat is a sheet that is pulled over the page. The old words go and then the new ones come, so nothing is
                // lighter or darker than the page, the chat, and the sheet without words, as it is beside them.
                let chat = try #require(name == "to the chat" ? film.pictures.last : film.pictures.first)
                let beside = Int(layout.chat().minX / film.square) + 1, middle = film.rows / 2 * film.columns
                #expect(film.flashes(over: chat.squares[middle + beside], tolerance: 0.12) == [], "\(name)")
                await window.rest()
            }
            shell.showFullChat(from: .pointer)
            try await Task.sleep(for: .milliseconds(70) * shell.motion.slowness)
            let before = try #require(window.stage.framesOnScreen["chat"])
            // While the way back is worked out it still goes on. It never begins again from the panel or from the end.
            let back = await watch { shell.showPage(from: .pointer) }.compactMap { $0["chat"]?.minX }
            let turn = try #require(back.first)
            #expect(
                turn < before.minX + 1 && turn > window.stage.pages.frameOnScreenOfActive.minX - 1, "it turns around where it is")
            // Until the way back is worked out it goes on, for a moment.
            let turned = try #require(back.min().flatMap(back.firstIndex))
            #expect(turned < 4, "it turns around at once")
            let way = back[turned...]
            #expect(zip(way, way.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "and goes one way: \(way)")
            await window.rest()
            #expect(window.stage.framesOnScreen["chat"] == layout.assistantPanel)
        }

        @Test func `setup opens into the window without a flash`() async throws {
            await pageAndChat()
            window.shell.space.search.choose(.duckDuckGo)
            window.showSetup()
            while let setup = window.setup, setup.step != .ready { setup.skip() }
            await window.rest()
            let film = try await Film.take(of: window, seconds: 0.6) { window.setup?.skip() }.coarse(5)
            #expect(window.setup == nil && film.pictures.count > 12)
            // The page inside grows out of the middle, so only what lies left of it can be compared.
            #expect(film.flashes(in: CGRect(x: 0, y: 0, width: 240, height: 800), tolerance: 0.35) == [])
        }
    }
}
