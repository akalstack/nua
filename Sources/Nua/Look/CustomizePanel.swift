import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// Whether the editor of a window is open. The new tab behind it shows every change at once.
@Observable
final class Customizer {
    fileprivate(set) var isOpen = false
    /// How the browser looked when it was opened, for Discard.
    fileprivate(set) var before: Look?
    /// What went wrong with a picture.
    fileprivate(set) var problem: String?
    fileprivate(set) var isReading = false
    @ObservationIgnored fileprivate var moved: () -> Void = {}
    /// Somebody is about to open it, so it can be built before the click.
    @ObservationIgnored fileprivate(set) var approach: () -> Void = {}

    func use(_ file: URL, in look: ProfileLook, at place: PicturePlace, isForDark: Bool) {
        read { () async throws(OwnPictures.Problem) in try await look.usePicture(file, at: place, isForDark: isForDark) }
    }

    func useFigure(_ file: URL, in look: ProfileLook) {
        read { () async throws(OwnPictures.Problem) in try await look.useFigure(file) }
    }

    private func read(_ body: @escaping () async throws(OwnPictures.Problem) -> Void) {
        problem = nil
        isReading = true
        Task {
            do throws(OwnPictures.Problem) { try await body() } catch { problem = error.words }
            isReading = false
        }
    }
}

extension ShellModel {
    /// Opens the editor beside a new tab. A private window has one fixed look.
    func customize(from origin: ActionOrigin) {
        guard !space.look.isFixed, !customizer.isOpen else { return }
        if view != .start { perform(.newTab, from: origin) }
        customizer.problem = nil
        customizer.before = space.look.look
        customizer.isOpen = true
        customizer.moved()
    }

    func endCustomizing() {
        guard customizer.isOpen else { return }
        customizer.isOpen = false
        customizer.moved()
        stage?.focusInput(selectingAll: false)
    }
}

/// The editor beside a new tab: a sheet of its own, and in a narrow window a panel over it.
final class CustomizePanel: SurfaceView {
    private let shell: ShellModel
    /// Most windows are never customized, so it is built when it is opened for the first time, and then kept.
    private(set) var content: HostView<AnyView>?
    private var room = CGSize.zero
    private let shade = PanelShadow(fill: Theme.surface, radius: Theme.sheetRadius)

    init(shell: ShellModel) {
        self.shell = shell
        super.init(fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("Customize"))
        shell.customizer.moved = { [weak self] in
            guard let self, let stage = superview as? StageView else { return }
            // Without "self" it is the one given to init, and the shell would hold itself for good.
            stage.arrange(self.shell.motion.panelSpring())
            if self.shell.customizer.isOpen { window?.makeFirstResponder(content) }
        }
        shell.customizer.approach = { [weak self] in self?.build() }
        isHidden = true
        shade.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        (superview as? StageView)?.place(shade, on: .side, under: self)
    }

    /// All of it, also while it is out of sight, so nothing is left to do while it moves.
    private func build() {
        guard content == nil else { return }
        let view = HostView.of(CustomizeView(shell: shell), shell.motion, shell.space.look)
        view.frame = CGRect(origin: .zero, size: room)
        addSubview(view)
        content = view
        view.layoutSubtreeIfNeeded()
        // Out of sight each layout only notes that there is one to do, and the first one can ask for another.
        for _ in 0..<4 where view.isBehind { view.catchUp() }
    }

    override func cancelOperation(_ sender: Any?) { shell.endCustomizing() }

    /// It belongs to a new tab. Going anywhere else closes it.
    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        if layout.view != .start { shell.customizer.isOpen = false }
        let isOpen = shell.customizer.isOpen, place = layout.editor
        let away = place.offsetBy(dx: place.width + ShellLayout.margin * 2, dy: 0)
        room = place.size
        if isOpen, isHidden {
            for view in [self, shade] as [NSView] {
                view.move(to: away, with: nil)
                view.alphaValue = 0
                view.isHidden = false
            }
            build()
        }
        guard !isHidden else { return }
        shade.isLow = layout.isEditorBeside
        content?.frame = CGRect(origin: .zero, size: place.size)
        for view in [self, shade] as [NSView] {
            view.move(to: isOpen ? place : away, with: spring)
            view.fade(to: isOpen ? 1 : 0, over: spring == nil ? nil : MotionToken.dissolve)
        }
        guard !isOpen else { return }
        Task { [weak self] in
            if let spring { try? await Task.sleep(for: .seconds(spring.duration)) }
            guard let self, !shell.customizer.isOpen else { return }
            (isHidden, shade.isHidden) = (true, true)
        }
    }
}

private struct CustomizeView: View {
    let shell: ShellModel
    private var look: ProfileLook { shell.space.look }
    static let edge: CGFloat = 18
    /// Three beside each other.
    static let picture = CGSize(width: 86, height: 60)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(say("Customize")).words(15, .semibold).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 12) { shell.endCustomizing() }
            }
            .padding(.leading, Self.edge).padding(.trailing, 6).frame(height: 40).padding(.bottom, 4)
            FadingScroll {
                VStack(alignment: .leading, spacing: 28) {
                    AppearancePicker(look: shell.look)
                    CustomizePart(say("Colors")) {
                        ThemeGrid(look: look, width: Self.picture.width, height: Self.picture.height)
                        ColorRow(look: look)
                    }
                    CustomizePart(say("Whole themes")) { WholeThemeGrid(shell: shell) }
                    CustomizePart(say("Make your own")) { ThemeMakerView(shell: shell) }
                    CustomizePart(say("New tab")) {
                        BackgroundChoice(look: look)
                        PartSwitches(shell: shell)
                    }
                    CustomizePart(say("Letters and corners")) { StyleChoice(look: look) }
                    CustomizePart(say("Pictures")) { PicturesChoice(look: look, customizer: shell.customizer) }
                    CustomizePart(say("Figure")) { FigureChoice(look: look, customizer: shell.customizer) }
                    CustomizePart(say("App icon")) { AppIconChoice(look: look) }
                    Button(say("Back to the Original")) { look.goBackToOriginal() }.disabled(look.isOriginal)
                }
                .padding(.horizontal, Self.edge).padding(.top, 4).padding(.bottom, 20)
            }
            HStack(spacing: 6) {
                Button(say("Undo")) { look.undo() }.disabled(!look.canUndo)
                if let before = shell.customizer.before {
                    Button(say("Discard")) { look.goBack(to: before) }.disabled(before == look.look)
                        .help(say("Back to how it was when you opened this"))
                }
                Spacer()
                Button(say("Keep…")) {
                    if let name = shell.askThemeName(
                        say("Keep this as a theme"), shell.space.maker.name ?? say("My theme"), button: say("Keep"))
                    {
                        look.keep(as: name)
                    }
                }
                .disabled(look.isKept).help(say("Saves it under Themes in this profile"))
            }
            .padding(.horizontal, Self.edge - 4).padding(.vertical, 12)
        }
        .buttonStyle(.quiet).tint(Theme.accent)
        .onExitCommand { shell.endCustomizing() }
    }
}

private struct CustomizePart<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) { (self.title, self.content) = (title, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All whole themes, in the same grid as the colors.
private struct WholeThemeGrid: View {
    let shell: ShellModel
    @State private var busy: String?

    var body: some View {
        let look = shell.space.look
        ThemeGrid.Columns(width: CustomizeView.picture.width) {
            PictureChoice(name: say("Standard"), isChosen: look.isOriginal, height: CustomizeView.picture.height) {
                look.goBackToOriginal()
            } picture: {
                SlantedWindow().environment(\.palette, .selancar).environment(\.style, .standard)
            }
            ForEach(look.themes) { theme in
                PictureChoice(
                    name: busy == theme.id ? say("Drawing…") : theme.name, isChosen: look.isWearing(theme),
                    height: CustomizeView.picture.height
                ) {
                    busy = theme.id
                    Task {
                        await shell.wear(theme)
                        busy = nil
                    }
                } picture: {
                    ThemePreview(look: look, theme: theme)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say("Whole themes"))
    }
}

/// Its own control: the one of macOS turns grey while the window is not in front.
struct AppearancePicker: View {
    let look: LookSettings

    var body: some View {
        ChoiceRow(name: say("Light or dark"), all: Appearance.allCases, chosen: look.appearance, title: { $0.title }) {
            look.set($0)
        }
    }
}

/// A few words of which one is chosen, as wide as the panel. It looks like a `ChoiceBar`.
struct ChoiceRow<Value: Hashable>: View {
    let name: String
    let all: [Value]
    let chosen: Value
    let title: (Value) -> String
    let choose: (Value) -> Void
    @Environment(MotionSettings.self) private var motion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { value in
                One(title: title(value), isChosen: value == chosen) { withAnimation(motion.fade) { choose(value) } }
            }
        }
        .padding(2)
        .background(Rounded(Theme.buttonRadius).fill(scheme == .dark ? Theme.chrome : Theme.hover))
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }

    private struct One: View {
        let title: String
        let isChosen: Bool
        let action: () -> Void
        @State private var isHovering = false

        var body: some View {
            Button(action: action) {
                Text(title).words(12.5, isChosen ? .medium : .regular).lineLimit(1).fixedSize().padding(.horizontal, 4)
                    .foregroundStyle(isChosen || isHovering ? Theme.ink : Theme.quiet)
                    .frame(maxWidth: .infinity).frame(height: 26)
                    .background {
                        if isChosen {
                            Rounded(Theme.smallRadius).fill(Theme.highlight)
                        } else if isHovering {
                            Rounded(Theme.smallRadius).fill(Theme.hover)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98, radius: 6))
            .pointed { isHovering = $0 }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }
}

// MARK: Background

private struct BackgroundChoice: View {
    let look: ProfileLook
    @Environment(\.colorScheme) private var scheme

    private var tab: NewTabLook { look.look.newTab }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
            choice(say("Glow"), .glow) {
                Ellipse().fill(Theme.glow).frame(width: 60, height: 22).blur(radius: 8)
            }
            choice(say("Plain"), .plain) { EmptyView() }
            ForEach(DrawnBackground.allCases) { drawn in
                choice(drawn.name, .drawn(drawn)) { DrawnPicture(kind: drawn) }
            }
            if tab.picture != nil {
                choice(say("Picture"), .picture) {
                    if let picture = look.picture(at: .newTab, Side(isDark: scheme == .dark))?.image {
                        Image(decorative: picture, scale: 1).resizable().scaledToFill()
                            .opacity(look.look.picture(at: .newTab)?.opacity(at: .newTab) ?? 1)
                    } else {
                        Sign("photo").foregroundStyle(Theme.symbol)
                    }
                }
            }
        }
    }

    private func choice(_ name: String, _ background: NewTabLook.Background, @ViewBuilder picture: () -> some View) -> some View {
        let picture = picture()
        return PictureChoice(name: name, isChosen: tab.background == background, height: 54) {
            look.change { $0.newTab.background = background }
        } picture: {
            ZStack {
                Rectangle().fill(Theme.surface)
                picture
            }
        }
    }
}

/// A drawn background in small.
private struct DrawnPicture: NSViewRepresentable {
    let kind: DrawnBackground
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    final class Canvas: NSView {
        var kind = DrawnBackground.dawn
        var palette = Palette.selancar
        override var isFlipped: Bool { true }
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            guard let layer, bounds.width > 0 else { return }
            layer.sublayers = BackdropDrawing.layers(kind, in: bounds.size)
            BackdropDrawing.paint(layer, in: palette, effectiveAppearance.side)
        }
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            needsDisplay = true
        }
    }

    func makeNSView(context: Context) -> Canvas {
        let view = Canvas()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: Canvas, context: Context) {
        (view.kind, view.palette) = (kind, palette)
        view.needsDisplay = true
    }
}

// MARK: Parts

private struct PartSwitches: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let look = shell.space.look, tab = look.look.newTab
        VStack(spacing: 10) {
            row(say("Logo"), tab.showsLogo) { isOn in look.change { $0.newTab.showsLogo = isOn } }
            row(say("Shortcuts below the input"), tab.showsShortcuts) { isOn in
                withAnimation(motion.fade) { look.change { $0.newTab.showsShortcuts = isOn } }
            }
            if tab.showsShortcuts { ShortcutList(shell: shell).transition(.opacity) }
        }
    }

    private func row(_ title: String, _ isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).words(13).foregroundStyle(Theme.ink).accessibilityHidden(true)
            Spacer(minLength: 8)
            SwitchButton(title: title, isOn: isOn, set: set)
        }
    }
}

/// The same ones as on the page. Each opens a list of what can stand in its place.
private struct ShortcutList: View {
    let shell: ShellModel

    var body: some View {
        VStack(spacing: 4) {
            ForEach(shell.startShortcuts, id: \.self) { one in
                HStack(spacing: 4) {
                    Menu {
                        ShortcutMenu(shell: shell, one: one, isInList: true)
                    } label: {
                        HStack(spacing: 8) {
                            StartShortcutPicture(shortcut: one, service: shell.service(of: one), side: 26, isStill: true)
                            Text(shell.title(of: one)).words(12.5).foregroundStyle(Theme.ink).fadesOut()
                            Sign("chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                        }
                        .padding(.horizontal, 8).frame(height: 36).contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .background(Rounded(Theme.buttonRadius).fill(Theme.hover))
                    .accessibilityLabel(shell.title(of: one))
                    IconButton(symbol: "xmark", label: say("Remove \(shell.title(of: one))"), iconSize: 10) {
                        shell.removeShortcut(one)
                    }
                }
            }
            if shell.chosenShortcuts.hasRoom {
                Menu {
                    ShortcutChoices(shell: shell) { new in shell.changeShortcuts { $0.add(new) } }
                } label: {
                    Label(say("Add a shortcut"), sign: "plus").words(12.5).foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: 32)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say("Shortcuts below the input"))
    }
}
