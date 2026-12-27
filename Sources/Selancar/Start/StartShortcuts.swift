import SelancarAI
import SelancarAssistant
import SelancarCore
import SwiftUI

/// What stands below the input of a new tab: up to four things, each with a picture and a word. The person chooses them.
extension StartShortcut {
    /// Of what the person made only its kind, see `ShellModel.title(of:)`.
    var title: String {
        switch self {
        case .skills: say("Skills")
        case .routines: say("Routines")
        case .tasks: say("Tasks")
        case .gallery: say("Gallery")
        case .chat: say("Chat")
        case .bookmarks: say("Bookmarks")
        case .history: say("History")
        case .downloads: say("Downloads")
        case .passwords: say("Passwords")
        case .skill: say("Skill")
        case .routine: say("Routine")
        case .macro: say("Macro")
        }
    }

    /// Passwords have none, and neither has what the person made.
    var command: BrowserCommand? {
        switch self {
        case .skills: .showSkills
        case .routines: .showRoutines
        case .tasks: .showTasks
        case .gallery: .showGallery
        case .chat: .newChat
        case .bookmarks: .showBookmarks
        case .history: .showHistory
        case .downloads: .showDownloads
        case .passwords, .skill, .routine, .macro: nil
        }
    }
}

extension ShellModel {
    /// Only what works now: without AI most of the usual ones are not there, and their places are kept for them.
    var startShortcuts: [StartShortcut] { chosenShortcuts.all.filter(works) }

    /// Also those that cannot be used now, such as without AI. In the place of something that was deleted stands a usual one.
    var chosenShortcuts: StartShortcuts {
        space.look.look.newTab.shortcuts.filled { one in
            switch one {
            // As long as the lists are being read, nothing is gone.
            case .skill(let id): skills.map { !$0.hasRead || $0[id] != nil } ?? true
            case .routine(let id): profile.routines.map { !$0.hasRead || $0[id] != nil } ?? true
            case .macro(let id): macro(id) != nil
            default: true
            }
        }
    }

    private func macro(_ id: String) -> Macro? { UUID(uuidString: id).flatMap { macros[$0] } }

    private func works(_ one: StartShortcut) -> Bool {
        switch one {
        case .skills: isAvailable(.showSkills) && !usableSkills.isEmpty
        case .chat: chats != nil && isAvailable(.newChat)
        case .skill(let id): usableSkills.contains { $0.id == id }
        case .routine(let id): isAvailable(.showRoutines) && profile.routines?[id] != nil
        case .macro(let id): macro(id) != nil
        default: one.command.map(isAvailable) ?? true
        }
    }

    func title(of one: StartShortcut) -> String {
        let name: String? =
            switch one {
            case .skill(let id): skills?[id]?.skill.title
            case .routine(let id): profile.routines?[id]?.routine.plan.title
            case .macro(let id): macro(id)?.name
            default: nil
            }
        return name.flatMap { $0.isEmpty ? nil : $0 } ?? one.title
    }

    /// The service that something of the person works on, for its icon.
    func service(of one: StartShortcut) -> String? {
        switch one {
        case .skill(let id): ServiceMark.service(ofSites: skills?[id]?.skill.sites ?? [])
        case .macro(let id): ServiceMark.service(ofSites: macro(id)?.sites ?? [])
        default: nil
        }
    }

    /// What can stand there and is of this profile: skills, routines and macros, by name.
    var ownShortcuts: [(kind: String, all: [StartShortcut])] {
        func sorted(_ all: [StartShortcut]) -> [StartShortcut] {
            all.sorted { title(of: $0).localizedStandardCompare(title(of: $1)) == .orderedAscending }
        }
        let routines = isAvailable(.showRoutines) ? profile.routines?.all ?? [] : []
        return [
            (say("Skills"), sorted(usableSkills.map { .skill($0.id) })),
            (say("Routines"), sorted(routines.map { .routine($0.routine.id) })),
            (say("Macros"), sorted(macros.all.map { .macro($0.id.uuidString) })),
        ].filter { !$0.all.isEmpty }
    }

    var placesForShortcuts: [StartShortcut] { StartShortcut.places.filter(works) }

    func open(_ one: StartShortcut) {
        switch one {
        // The same list as with "/", so what is chosen waits in the input of this tab.
        case .skills: togglePicker(.skills)
        // This tab is new already.
        case .chat: beginToAsk()
        case .passwords: openSettings(.passwords)
        case .skill(let id): if let skill = usableSkills.first(where: { $0.id == id }) { startHere(skill) }
        case .routine(let id): startRoutine(id)
        case .macro(let id): if let macro = macro(id) { startWithItsSite(macro) }
        default: if let command = one.command { perform(command, from: .pointer) }
        }
    }

    private func startRoutine(_ id: String) {
        guard let routines = profile.routines, let info = routines[id] else { return }
        if !info.isRunning { routines.start(id) }
        notify(
            Notice(
                text: say("“\(info.routine.plan.title)” is running"), kind: Routines.noticeKind,
                action: (
                    say("Show"),
                    { [weak self] in
                        routines.chosenID = id
                        self?.showRoutines()
                    }
                )))
    }

    /// A macro needs its page, so this tab goes there first. One that starts by itself does so there.
    private func startWithItsSite(_ macro: Macro) {
        guard let tab = store.activeID, let site = macro.sites.first,
            let address = URL(string: "https://" + site + macro.path)
        else { return editMacro(macro) }
        store.load(address, in: tab)
        guard !macro.trigger.isByItself else { return }
        Task { [weak self] in
            // Whoever goes somewhere else meanwhile does not want it any more.
            for _ in 0..<200 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, store.activeID == tab, let page = store.models[tab]?.page else { return }
                guard !page.isLoading, canUseMacros, page.url != nil else { continue }
                return runMacro(macro)
            }
        }
    }

    // MARK: Changing them

    var canChangeShortcuts: Bool { !space.look.isFixed }

    /// - Parameter words: What a line says about it, with Undo.
    func changeShortcuts(_ words: String? = nil, _ body: (inout StartShortcuts) -> Void) {
        let look = space.look, before = look.look.newTab
        var new = chosenShortcuts
        body(&new)
        guard new != before.shortcuts else { return }
        look.change { $0.newTab.shortcuts = new }
        if let words { tellShortcuts(words, before) }
    }

    /// All of them at once. Which they are is kept.
    func hideShortcuts() {
        let look = space.look, before = look.look.newTab
        guard canChangeShortcuts, before.showsShortcuts else { return }
        withAnimation(motion.fade) { look.change { $0.newTab.showsShortcuts = false } }
        tellShortcuts(say("Shortcuts are hidden. Customize brings them back"), before)
    }

    func removeShortcut(_ one: StartShortcut) {
        // What cannot be seen now does not hold a row open that would be empty.
        guard startShortcuts.contains(where: { $0 != one }), chosenShortcuts.all.count > 1 else { return hideShortcuts() }
        withAnimation(motion.move(.neighbors)) { changeShortcuts(say("“\(title(of: one))” was removed")) { $0.remove(one) } }
    }

    private func tellShortcuts(_ words: String, _ before: NewTabLook) {
        notify(
            Notice(
                text: words, kind: "shortcuts",
                action: (
                    say("Undo"),
                    { [weak self] in
                        guard let self else { return }
                        withAnimation(motion.fade) {
                            self.space.look.change {
                                ($0.newTab.shortcuts, $0.newTab.showsShortcuts) = (before.shortcuts, before.showsShortcuts)
                            }
                        }
                        closeNotice()
                    }
                )))
    }

    /// One step to a side, past those that cannot be seen now.
    func moveShortcut(_ one: StartShortcut, by steps: Int) {
        let seen = startShortcuts
        guard steps != 0, let from = seen.firstIndex(of: one) else { return }
        let to = min(max(from + steps, 0), seen.count - 1)
        withAnimation(motion.move(.neighbors)) { changeShortcuts { $0.move(one, to: seen[to]) } }
    }
}

// MARK: The row

struct StartShortcutRow: View {
    let shell: ShellModel
    let isOnPicture: Bool
    /// Here and not in the button: beside the list the row can be a smaller one, with buttons of its own.
    @State private var rest = PictureRest()
    @State private var held: Held?
    @Environment(MotionSettings.self) private var motion

    /// One that lies in the hand, and the place it would get.
    private struct Held: Equatable {
        let one: StartShortcut
        var distance: CGFloat
        var steps: Int
    }

    var body: some View {
        let _ = WorkCount.built("StartShortcuts")
        // In a narrow window they are smaller, and the words go last.
        ViewThatFits(in: .horizontal) {
            ForEach(StartShortcutLabel.Size.allCases, id: \.self) { row($0) }
        }
    }

    private func row(_ size: StartShortcutLabel.Size) -> some View {
        let all = shell.startShortcuts
        return HStack(spacing: StartShortcutLabel.gap) {
            ForEach(all, id: \.self) { one in
                StartShortcutButton(
                    shortcut: one, title: shell.title(of: one), service: shell.service(of: one), size: size,
                    isOnPicture: isOnPicture, isStill: one == .tasks && rest.isResting || held != nil
                ) {
                    if one == .tasks, rest.isResting { rest.pointerCameOrWent(at: shell.pointerPlace()) }
                } action: {
                    if one == .tasks { rest.click(at: shell.pointerPlace()) }
                    shell.open(one)
                }
                .modifier(ShortcutMoves(shell: shell, one: one))
                .offset(x: offset(of: one, in: all, size))
                .zIndex(held?.one == one ? 1 : 0)
                .highPriorityGesture(drag(one, all, size), including: shell.canChangeShortcuts ? .all : .subviews)
            }
        }
        .fixedSize()
    }

    private func step(_ size: StartShortcutLabel.Size) -> CGFloat { size.width + StartShortcutLabel.gap }

    /// The one in the hand is below the pointer, and those it passes make room for it.
    private func offset(of one: StartShortcut, in all: [StartShortcut], _ size: StartShortcutLabel.Size) -> CGFloat {
        guard let held else { return 0 }
        if held.one == one { return held.distance }
        guard let from = all.firstIndex(of: held.one), let index = all.firstIndex(of: one) else { return 0 }
        let to = from + held.steps
        if from < index, index <= to { return -step(size) }
        if to <= index, index < from { return step(size) }
        return 0
    }

    private func drag(_ one: StartShortcut, _ all: [StartShortcut], _ size: StartShortcutLabel.Size) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { drag in
            guard let from = all.firstIndex(of: one) else { return }
            let step = step(size), room = CGFloat(-from) * step...CGFloat(all.count - 1 - from) * step
            // A little further than the row, so the end can be felt.
            let distance = drag.translation.width, inside = min(max(distance, room.lowerBound), room.upperBound)
            let steps = Int((inside / step).rounded())
            withAnimation(steps == held?.steps ? nil : motion.move(.neighbors)) {
                held = Held(one: one, distance: held?.distance ?? 0, steps: steps)
            }
            held?.distance = inside + (distance - inside) * 0.25
        }
        .onEnded { _ in
            let steps = held?.steps ?? 0
            // The place in the row and the way to it change together, so nothing jumps.
            withAnimation(motion.move(.neighbors)) {
                held = nil
                if steps != 0, let from = all.firstIndex(of: one) {
                    shell.changeShortcuts { $0.move(one, to: all[from + steps]) }
                }
            }
        }
    }
}

/// The menu of one of them, and the same for the keyboard and VoiceOver: Option with an arrow moves it.
private struct ShortcutMoves: ViewModifier {
    let shell: ShellModel
    let one: StartShortcut

    func body(content: Content) -> some View {
        if shell.canChangeShortcuts {
            content
                .contextMenu { ShortcutMenu(shell: shell, one: one) }
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                    guard press.modifiers.contains(.option) else { return .ignored }
                    shell.moveShortcut(one, by: press.key == .leftArrow ? -1 : 1)
                    return .handled
                }
                .accessibilityAction(named: say("Move Left")) { shell.moveShortcut(one, by: -1) }
                .accessibilityAction(named: say("Move Right")) { shell.moveShortcut(one, by: 1) }
                .accessibilityAction(named: say("Remove")) { shell.removeShortcut(one) }
        } else {
            content
        }
    }
}

/// What can be done with one, on the page and in Customize.
struct ShortcutMenu: View {
    let shell: ShellModel
    let one: StartShortcut
    /// In Customize they stand below each other, and the switch above them hides all.
    var isInList = false

    var body: some View {
        let seen = shell.startShortcuts, place = seen.firstIndex(of: one)
        Menu(say("Change")) {
            ShortcutChoices(shell: shell, chosen: one) { new in shell.changeShortcuts { $0.change(one, to: new) } }
        }
        if shell.chosenShortcuts.hasRoom {
            Menu(say("Add")) { ShortcutChoices(shell: shell) { new in shell.changeShortcuts { $0.add(new) } } }
        }
        Divider()
        Button(isInList ? say("Move Up") : say("Move Left")) { shell.moveShortcut(one, by: -1) }
            .disabled(place == nil || place == 0)
        Button(isInList ? say("Move Down") : say("Move Right")) { shell.moveShortcut(one, by: 1) }
            .disabled(place == nil || place == seen.count - 1)
        Divider()
        Button(say("Remove")) { shell.removeShortcut(one) }
        Button(say("Reset")) {
            withAnimation(shell.motion.fade) {
                shell.changeShortcuts(say("The usual shortcuts are back")) { $0 = .usual }
            }
        }
        .disabled(shell.chosenShortcuts == .usual)
        if !isInList { Button(say("Hide Shortcuts")) { shell.hideShortcuts() } }
    }
}

/// Everything that can stand there and does not yet. The one that is chosen has a mark.
struct ShortcutChoices: View {
    let shell: ShellModel
    var chosen: StartShortcut?
    let choose: (StartShortcut) -> Void

    var body: some View {
        list(shell.placesForShortcuts)
        let own = shell.ownShortcuts
        if !own.isEmpty { Divider() }
        ForEach(own, id: \.kind) { kind in
            Menu(kind.kind) { list(kind.all) }
        }
    }

    private func list(_ all: [StartShortcut]) -> some View {
        let there = shell.chosenShortcuts.all
        return ForEach(all, id: \.self) { one in
            Toggle(shell.title(of: one), isOn: Binding(get: { one == chosen }, set: { _ in choose(one) }))
                // To add one twice makes no sense. To change to one that is there swaps the two.
                .disabled(chosen == nil && there.contains(one))
        }
    }
}

// MARK: One of them

/// A click on **Tasks** does not move its picture, and neither does the row when it glides aside below a pointer that rests,
/// or back. Only a pointer that really left and came back does.
struct PictureRest: Equatable {
    private var clicked: CGPoint?
    var isResting: Bool { clicked != nil }

    mutating func click(at pointer: CGPoint) { clicked = pointer }

    /// A hand that rests still trembles a little.
    mutating func pointerCameOrWent(at pointer: CGPoint) {
        guard let place = clicked, hypot(pointer.x - place.x, pointer.y - place.y) > 4 else { return }
        clicked = nil
    }
}

/// Only the ground changes below the pointer, and the picture moves once inside its place. The word stands still.
private struct StartShortcutButton: View {
    let shortcut: StartShortcut
    let title: String
    let service: String?
    let size: StartShortcutLabel.Size
    let isOnPicture: Bool
    let isStill: Bool
    let pointerCameOrWent: () -> Void
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = Rounded(Theme.cardRadius)
        Button(action: action) {
            StartShortcutLabel(
                shortcut: shortcut, title: title, service: service, size: size, isLit: isHovering || isFocused, isStill: isStill
            )
            .background {
                if isOnPicture { shape.fill(Theme.surface.opacity(0.75)) }
                shape.fill(isHovering ? Theme.hover : .clear)
            }
            .contentShape(Rectangle())
            .contentShape(.focusEffect, shape)
        }
        // Pressed, the others get a little smaller, and their picture with them.
        .buttonStyle(PressStyle(scale: shortcut == .tasks ? 1 : 0.97, radius: Theme.cardRadius))
        .focused($isFocused)
        .onHover {
            pointerCameOrWent()
            isHovering = $0
        }
        // The whole name, where it can be cut or is not there.
        .help(size == .plain || shortcut.isOwn ? title : "")
        .accessibilityLabel(title)
    }
}

/// Something of the person's that works on one service has the icon of that. All others have the picture of their kind.
struct StartShortcutPicture: View {
    let shortcut: StartShortcut
    var service: String?
    var side = FeaturePictureView.side
    var isLit = false
    var isStill = false

    var body: some View {
        Group {
            if let service {
                ServiceIcon(mark: .service(service), size: side * 0.8, hasTile: true)
            } else {
                FeaturePicture(drawing: .init(shortcut), side: side, isLit: isLit, isStill: isStill)
            }
        }
        .frame(width: side, height: side)
    }
}

/// A picture with its word below.
struct StartShortcutLabel: View {
    enum Size: CaseIterable {
        case usual, small, plain
        var picture: CGFloat { self == .usual ? FeaturePictureView.side : 34 }
        /// All of them are as wide as this at least, so they stand in even steps.
        var width: CGFloat { self == .usual ? 92 : self == .small ? 68 : 50 }
    }
    static let gap: CGFloat = 8
    let shortcut: StartShortcut
    let title: String
    var service: String?
    var size = Size.usual
    var isLit = false
    var isStill = false

    var body: some View {
        VStack(spacing: 6) {
            StartShortcutPicture(shortcut: shortcut, service: service, side: size.picture, isLit: isLit, isStill: isStill)
            if size != .plain {
                let word = Text(title).words(size == .usual ? 12.5 : 12, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                // A name somebody gave can be of any length. Ours are short.
                if shortcut.isOwn { word.frame(width: size.width - 12) } else { word.fixedSize() }
            }
        }
        .padding(.vertical, 8).padding(.horizontal, shortcut.isOwn ? 0 : 8).frame(minWidth: size.width)
    }
}
