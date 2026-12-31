import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// What is drawn on top is what the pointer reaches. Pictures of each part of the window say what is drawn, so nothing here
/// believes what the code says about itself.
extension AppTests {
    @Suite struct LayerTests {
        // MARK: The window in many states

        enum State: String, CaseIterable, CustomTestStringConvertible {
            case page, start, sidebarClosed, peeking, tabsOnTop, tabsOnTopStart, fullScreen, panel, fullChat, split, splitOnTop
            case address, commands, find, site, siteOnTop, tabsPicker, modelPicker, addPicker, pickerInPanel, list
            case notice, noticeInPanel, customize, link, linkAndPanel, linkAndCommands, narrow, noticeOverPicker
            var testDescription: String { rawValue }

            func set(_ shell: ShellModel, _ window: BrowserWindow, _ ids: [TabID]) async {
                func onTop() { shell.look.set(TabLayout.horizontal) }
                func close() { if shell.isSidebarOpen { shell.toggleSidebar(from: .keyboard) } }
                func newTab() { _ = shell.store.openNewTab(from: .keyboard) }
                func panel() { if !window.stage.layout.isAssistantOpen { shell.toggleAssistant(from: .keyboard) } }
                func notice() { shell.notify(Notice(text: "Something was put away", action: ("Undo", {}))) }
                func look() async {
                    guard let page = shell.store.activePage?.engine else { return }
                    let new = PaintedPage(engine: PaintedEngine())
                    shell.store.page(page, didOpen: new, placement: .peek)
                    new.load(URL(string: "https://elsewhere.example/story")!)
                    await window.rest()
                }
                switch self {
                case .page: break
                case .start: newTab()
                case .sidebarClosed: close()
                case .peeking:
                    close()
                    await window.rest()
                    shell.setPeeking(true, from: .keyboard)
                case .tabsOnTop: onTop()
                case .tabsOnTopStart:
                    onTop()
                    newTab()
                case .fullScreen:
                    shell.isFullScreen = true
                    window.stage.arrange(nil)
                case .panel: panel()
                case .fullChat: shell.showFullChat(from: .keyboard)
                case .split: shell.openSideBySide(ids, from: .keyboard)
                case .splitOnTop:
                    onTop()
                    shell.openSideBySide(ids, from: .keyboard)
                case .address: shell.openBar(.address, from: .keyboard)
                case .commands: shell.openBar(.commands, from: .keyboard)
                case .find: shell.openFind()
                case .site: shell.toggleSitePanel(from: .keyboard)
                case .siteOnTop:
                    onTop()
                    await window.rest()
                    shell.toggleSitePanel(from: .keyboard)
                case .tabsPicker, .modelPicker, .addPicker, .noticeOverPicker:
                    newTab()
                    await window.rest()
                    shell.togglePicker(self == .tabsPicker ? .tabs : self == .addPicker ? .add : .providers)
                    if self == .noticeOverPicker { notice() }
                case .pickerInPanel:
                    panel()
                    await window.rest()
                    shell.togglePicker(.tabs)
                case .list:
                    newTab()
                    await window.rest()
                    shell.openList(from: .keyboard)
                case .notice: notice()
                case .noticeInPanel:
                    panel()
                    notice()
                case .customize: shell.customize(from: .keyboard)
                case .link: await look()
                case .linkAndPanel:
                    panel()
                    await look()
                case .linkAndCommands:
                    await look()
                    shell.openBar(.commands, from: .keyboard)
                case .narrow:
                    window.setContentSize(CGSize(width: 780, height: 520))
                    panel()
                }
                await window.rest()
            }
        }

        // MARK: What is drawn

        /// One of the views that lie on each other, and how much of it can be seen at every point.
        struct Part {
            let name: String, view: NSView
            let ink: NSBitmapImageRep?
            func isDrawn(at point: CGPoint, in stage: NSView) -> Bool {
                let place = view.convert(point, from: stage)
                guard let ink, view.bounds.contains(place), view.bounds.width > 0, view.bounds.height > 0 else { return false }
                let x = Int(place.x / view.bounds.width * CGFloat(ink.pixelsWide))
                let fromTop = view.isFlipped ? place.y : view.bounds.height - place.y
                let y = Int(fromTop / view.bounds.height * CGFloat(ink.pixelsHigh))
                guard x < ink.pixelsWide, y < ink.pixelsHigh else { return false }
                // Straight from the picture. A color for each point would take longer than all the rest.
                guard let bytes = ink.bitmapData, ink.bitsPerSample == 8, ink.samplesPerPixel == 4 else {
                    return (ink.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.6
                }
                let first = ink.bitmapFormat.contains(.alphaFirst) ? 0 : 3
                return bytes[y * ink.bytesPerRow + x * ink.bitsPerPixel / 8 + first] > 153
            }
        }

        /// The parts that make one surface together. A click on a letter of it may go to the ground of the same one.
        static let surfaces: [String: String] = {
            let all = [
                "frame": "frameGround background barPicture barGlow dragArea oldSheet",
                "bars":
                    "sheet sheetGround tint rim heads navigation mediaButton keptButtons address addressHead extensions tabBar tabBadge tail assistantButton sidebarButton",
                "page": "pages backdrop glow start", "sidebar": "sidebarGround sidebar profileGlow figure profiles",
                "panel": "chat sidePanel panelShadow",
            ]
            return Dictionary(
                uniqueKeysWithValues: all.flatMap { group in group.value.split(separator: " ").map { (String($0), group.key) } })
        }()

        /// It takes a click a few points beside what is drawn, because nobody could hit a line.
        static let edges: Set<String> = ["sidebarEdge", "panelEdge"]
        /// They lie over others as light, and are never what somebody points at.
        static let light: Set<String> = [
            "glow", "barGlow", "profileGlow", "veil", "labelArea", "ghost", "panelShadow", "rim", "backdrop",
        ]

        private func parts(of stage: StageView, drawn: Bool = true) -> [Part] {
            var names: [ObjectIdentifier: String] = [:]
            for child in Mirror(reflecting: stage).children {
                guard let view = Self.view(child.value), let name = child.label else { continue }
                names[ObjectIdentifier(view)] = name.replacing("$__lazy_storage_$_", with: "")
            }
            names[ObjectIdentifier(stage.pages.heads)] = "heads"
            func flat(_ view: NSView) -> [NSView] {
                view is StillView && names[ObjectIdentifier(view)] != "heads" ? view.subviews.flatMap(flat) : [view]
            }
            return stage.subviews.flatMap(flat).filter { $0 !== stage.backstage }.map { view in
                let name = names[ObjectIdentifier(view)] ?? String(describing: type(of: view))
                var ink: NSBitmapImageRep?
                if drawn, !view.isHiddenOrHasHiddenAncestor, view.alphaValue > 0.6, view.bounds.width >= 1,
                    view.bounds.height >= 1
                {
                    ink = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    if let ink {
                        ink.bitmapData.map { $0.update(repeating: 0, count: ink.bytesPerRow * ink.pixelsHigh) }
                        view.cacheDisplay(in: view.bounds, to: ink)
                    }
                }
                return Part(name: name, view: view, ink: ink)
            }
        }

        private static func view(_ value: Any) -> NSView? {
            if let view = value as? NSView { return view }
            let mirror = Mirror(reflecting: value)
            return mirror.displayStyle == .optional ? mirror.children.first.flatMap { view($0.value) } : nil
        }

        private func surface(_ name: String, _ stage: StageView) -> String {
            // On top they are a part of the bar, beside the page a part of the sidebar.
            if ["tabs", "player"].contains(name) { return stage.layout.tabs == .horizontal ? "bars" : "sidebar" }
            if name == "input" { return stage.layout.view == .page ? "panel" : "page" }
            if name == "list" { return stage.layout.view == .page || stage.shell.isListOpen ? "panel" : "page" }
            if name == "chat" { return stage.layout.view == .page ? "panel" : "page" }
            if name == "assistantButton" { return stage.layout.hasPanel || stage.shell.isListOpen ? "panel" : "bars" }
            // It stands in front of the sidebar.
            if name == "sidebarButton" { return stage.layout.isSidebarShown ? "sidebar" : "bars" }
            return Self.surfaces[name] ?? name
        }

        struct Wrong: Hashable, CustomStringConvertible {
            let what: String, drawn: String, reached: String
            var description: String { "\(what): drawn \(drawn), reached \(reached)" }
        }

        /// - Returns: Whether somebody who points at what is drawn there means this part.
        private func belongs(_ part: Part, to top: Part, at point: CGPoint, _ stage: StageView) -> Bool {
            let (mine, its) = (surface(part.name, stage), surface(top.name, stage))
            if mine == its { return true }
            let isCard = !["bars", "sidebar", "frame", "page", "panel"].contains(its)
            // What lies on the bare frame or on the bare sheet has no ground of its own.
            if its == "frame", ["bars", "sidebar"].contains(mine) { return true }
            if ["sheet", "sheetGround"].contains(top.name), mine == "page" { return true }
            // The frame of the window is moved by the empty parts of the bars and the sidebar.
            if part.name == "dragArea", ["bars", "sidebar"].contains(its) { return true }
            // The upper end of a page side by side is a part of the toolbar, with the line around both. So a button there
            // takes a click a few points beside it, as it does on the sheet of a single page.
            if ["dragArea", "navigation"].contains(part.name), top.name == "pages", point.y < stage.layout.toolbarBottom {
                return true
            }
            if Self.edges.contains(part.name) { return !isCard }
            // It darkens the whole page below it, and a click there closes it.
            if part.name == "linkPeek", its == "page" || its == "bars" && point.y > stage.layout.page.minY { return true }
            // Its round corner, or the last point of its edge.
            return [-9.0, 0, 9].contains { x in
                [-9.0, 0, 9].contains { y in part.isDrawn(at: CGPoint(x: point.x + x, y: point.y + y), in: stage) }
            }
        }

        private func look(at window: BrowserWindow) -> [Wrong: [CGPoint]] {
            let stage = window.stage, parts = parts(of: stage), step = 16.0
            let content = window.contentView!
            var wrong: [Wrong: [CGPoint]] = [:]
            func lit(_ view: NSView, _ found: inout [NSView]) {
                if let feels = view as? any FeelsPointer, feels.isLit { found.append(view) }
                for one in view.subviews { lit(one, &found) }
            }
            for y in stride(from: 4.0, to: stage.bounds.height, by: step) {
                for x in stride(from: 4.0, to: stage.bounds.width, by: step) {
                    let point = CGPoint(x: x, y: y), place = stage.convert(point, to: nil)
                    guard let top = parts.last(where: { !Self.light.contains($0.name) && $0.isDrawn(at: point, in: stage) })
                    else {
                        continue
                    }
                    let hit = content.hitTest(content.superview!.convert(place, from: nil))
                    let reached = hit.flatMap { hit in parts.last { hit.isDescendant(of: $0.view) } }
                    if let reached, !belongs(reached, to: top, at: point, stage) {
                        wrong[Wrong(what: "click", drawn: top.name, reached: reached.name), default: []].append(point)
                    } else if reached == nil {
                        wrong[Wrong(what: "click", drawn: top.name, reached: "nothing"), default: []].append(point)
                    }
                    window.pretendPointer = place
                    PointerLook.look()
                    var lights: [NSView] = []
                    lit(stage, &lights)
                    for one in lights {
                        guard let part = parts.last(where: { one.isDescendant(of: $0.view) }),
                            !belongs(part, to: top, at: point, stage)
                        else { continue }
                        wrong[Wrong(what: "light", drawn: top.name, reached: part.name), default: []].append(point)
                    }
                }
            }
            window.pretendPointer = CGPoint(x: -1000, y: -1000)
            PointerLook.look()
            return wrong
        }

        @Test(arguments: State.allCases) func `what is drawn on top gets the pointer`(_ state: State) async throws {
            let (shell, window) = testWindow(engine: PaintedEngine(), ai: .temporary(api: PretendAI.shared.api))
            defer { window.orderOut(nil) }
            shell.ai.set(.all)
            window.pretendsToBeActive = true
            var ids: [TabID] = []
            for name in ["reef", "tide"] {
                ids.append(shell.store.open(URL(string: "https://\(name).example/\(name)")!, from: .keyboard))
                await window.rest()
            }
            await state.set(shell, window, ids)
            let wrong = look(at: window)
            let lines = wrong.sorted { $0.value.count > $1.value.count }.map {
                "\($0.key), \($0.value.count) points, such as \($0.value[$0.value.count / 2])"
            }
            #expect(wrong.isEmpty, "\(lines.joined(separator: "\n"))")
        }

        // MARK: What is not there

        @Test func `every view of the window is on a named layer, in the order of the list`() async throws {
            let (shell, window) = testWindow(engine: PaintedEngine(), ai: .temporary(api: PretendAI.shared.api))
            defer { window.orderOut(nil) }
            shell.ai.set(.all)
            for state in [State.page, .panel, .link, .customize, .commands] {
                if state != .commands { _ = shell.store.open(URL(string: "https://reef.example/reef")!, from: .keyboard) }
                await state.set(shell, window, [])
                let layers = window.stage.subviews.map { window.stage.layers[$0] }
                #expect(!layers.contains(nil), "\(state)")
                #expect(layers.compactMap(\.self) == layers.compactMap(\.self).sorted(), "\(state)")
            }
        }

        @Test func `what is hidden never has the keyboard`() async throws {
            let (_, window) = testWindow()
            defer { window.orderOut(nil) }
            let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 80, height: 20))
            window.stage.place(field, on: .card)
            #expect(window.makeFirstResponder(field))
            window.makeFirstResponder(nil)
            field.isHidden = true
            #expect(!window.makeFirstResponder(field))
        }

        @Test func `a card that closes lets the click through at once`() async throws {
            let (shell, window) = testWindow(engine: PaintedEngine(), ai: .temporary(api: PretendAI.shared.api))
            defer { window.orderOut(nil) }
            shell.ai.set(.all)
            shell.motion.override(.full)
            _ = shell.store.openNewTab(from: .keyboard)
            await window.rest()
            func top(_ point: CGPoint) -> StageLayer? { window.stage.layer(at: point) }
            shell.togglePicker(.providers)
            await window.rest()
            let list = PickerView.frame(in: window.stage.layout, shell: shell), middle = CGPoint(x: list.midX, y: list.midY)
            #expect(top(middle) == .card)
            shell.closePicker(returnsKeyboard: true)
            #expect(top(middle) != .card)
            shell.customize(from: .pointer)
            await window.rest()
            let editor = window.stage.layout.editor, inEditor = CGPoint(x: editor.midX, y: editor.midY)
            #expect(top(inEditor) == .side)
            shell.endCustomizing()
            #expect(top(inEditor) != .side)
        }

        /// The old page stays on top until the new one is drawn, so nothing flashes. Two fingers on it would then move a page
        /// that is gone a moment later, and macOS keeps a whole gesture where it began: the new page seems to stand still.
        @Test func `right after a change of tabs the pointer reaches the new page`() async throws {
            let (shell, window) = testWindow(), pages = window.stage.pages
            let ids = (0..<3).map { shell.store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
            await window.rest()
            let point = CGPoint(x: window.stage.layout.page.midX, y: window.stage.layout.page.midY)
            for id in [ids[0], ids[1], ids[0], ids[2]] {
                shell.store.select(id, from: .pointer)
                let page = try #require(shell.store.models[id]?.page?.engine.view)
                let hit = window.stage.hitTest(window.stage.convert(point, to: window.stage.superview))
                #expect(hit?.isDescendant(of: page) == true, "\(hit.map { "\(type(of: $0))" } ?? "nothing")")
                #expect(pages.tab(at: point) == id)
            }
        }

        @Test func `a standstill is written down without a word about what was open`() async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "standstills-\(UUID().uuidString).log")
            defer { try? FileManager.default.removeItem(at: file) }
            let log = StandstillLog()
            log.start(file: file)
            func text() -> String {
                log.flush()
                return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            }
            // One turn of the main thread that takes too long.
            DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.3) }
            try await until("the note", sees: { text() }) { text().contains("Nua stood still for ") }

            let (shell, window) = testWindow()
            shell.store.open(URL(string: "https://secret.example/")!, from: .keyboard)
            await window.rest()
            let page = try #require(shell.store.activePage), stage = window.stage
            let point = CGPoint(x: stage.layout.page.midX, y: stage.layout.page.midY)
            let lid = NSView(frame: page.engine.view.superview!.bounds)
            page.engine.view.superview?.addSubview(lid)
            log.scrollBegins(at: point, over: page, in: stage, isPrivate: true)
            #expect(!text().contains("scroll"), "nothing of a private window")
            log.scrollBegins(at: point, over: page, in: stage, isPrivate: false)
            #expect(text().contains("a scroll over a page went to NSView") && !text().contains("secret"))
            for _ in 0..<3000 { log.note(.scrollLost("a view with a rather long name")) }
            #expect(text().utf8.count < 70_000, "it never grows for ever")
        }

        /// The person saw its menu below the button of the sidebar, with the tabs at the side.
        @Test func `the letter of a profile before the tabs is only in the window with tabs on top`() async throws {
            Preferences.useScratch()
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            center.addProfile("Life")
            let window = try #require(center.windows.first).window
            window.setContentSize(CGSize(width: 1200, height: 800))
            func badges() -> Int {
                func every(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(every) }
                return every(window.contentView!).count { ($0 as? HostView<AnyView>)?.name == "SpaceBadge" }
            }
            for _ in 0..<2 {
                await window.rest()
                #expect(badges() == 0)
                #expect(look(at: window).isEmpty)
                center.look.set(TabLayout.horizontal)
                await window.rest()
                #expect(badges() == 1)
                #expect(look(at: window).isEmpty)
                center.look.set(TabLayout.vertical)
                await window.rest()
                window.shell.showProfile(center.profiles.all[1].id)
            }
            await window.rest()
            let hidden = center.openPrivate(from: window.shell.space).window
            await hidden.rest()
            #expect(look(at: hidden).isEmpty)
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }
    }
}
