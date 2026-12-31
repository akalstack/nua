import CoreImage.CIFilterBuiltins
import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// The choice of a device, or where to cast, of a page in view.
    var sheetInView: (page: PageModel, sheet: PageModel.Sheet)? {
        guard view == .page else { return nil }
        return store.idsInView.lazy.compactMap { [store] in store.models[$0]?.page }
            .compactMap { page in page.sheet.map { (page, $0) } }
            .first { $0.1.shown.kind != .passkey && $0.1.shown.isElsewhere != true }
    }

    struct PasskeyAsk: Identifiable {
        let tab: TabID
        let page: PageModel
        let sheet: PageModel.Sheet
        var id: UInt64 { sheet.id }
    }

    /// One for each page in view. Below a look at a link, a page waits until that is closed.
    var passkeysInView: [PasskeyAsk] {
        guard view == .page else { return [] }
        return (peek.map { [$0.id] } ?? store.idsInView).compactMap { tab in
            guard let page = store.models[tab]?.page, page.waitsForPasskey, let sheet = page.sheet else { return nil }
            return PasskeyAsk(tab: tab, page: page, sheet: sheet)
        }
    }

    /// Escape ends it also while the page still has the keyboard, as after a click on it. Somebody who types elsewhere
    /// means that.
    func pressForPasskey(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]), !bar.isOpen,
            !sitePanel.isOpen
        else { return false }
        let responder = window.firstResponder as? NSView
        let focused = responder.flatMap { pageTab(under: $0) }
        guard responder == nil || focused != nil else { return false }
        guard let ask = passkeysInView.first(where: { $0.tab == focused ?? peek?.id ?? store.activeID }) else { return false }
        answer(ask.sheet, of: ask.page, .cancel)
        return true
    }

    func answer(_ sheet: PageModel.Sheet, of page: PageModel, _ answer: PageSheet.Answer) {
        guard page.sheet?.id == sheet.id else { return }
        (page.engine as? any SheetPage)?.reply(answer, to: sheet.id)
    }

    func take(_ shown: PageSheet, id: UInt64, of page: PageModel) {
        // The device would load the page beside the proxy.
        if shown.kind == .cast, space.proxy.isOn {
            notify(Notice(text: say("Casting does not work in a profile with a proxy"), kind: "cast"))
            (page.engine as? any SheetPage)?.reply(.cancel, to: id)
            return
        }
        let shown = shown.inOurWords
        let isNew = page.sheet?.id != id || page.sheet?.shown.title != shown.title
        withAnimation(motion.morph(.entry)) { page.sheet = PageModel.Sheet(id: id, shown: shown) }
        if isNew, shown.isElsewhere != true { announce(shown.title) }
    }
}

extension PageSheet {
    /// Chromium calls this Mac the profile of Chrome.
    var inOurWords: PageSheet {
        var new = self
        for index in new.rows.indices {
            if new.rows[index].kind == .mac { new.rows[index].title = say("This Mac") }
            if new.rows[index].isOfThisMac == true { new.rows[index].detail = say("This Mac") }
            if let state = new.rows[index].state { new.rows[index].detail = Self.words(for: state) }
        }
        if code != nil {
            new.title = creates == true ? say("Save a passkey on your phone") : say("Use a passkey from your phone")
            let scan = say("Scan this code with your phone’s camera. Keep Bluetooth on for both devices.")
            new.detail = takesKey == true ? scan + "\n" + say("Or connect your security key and touch it.") : scan
        }
        guard kind == .cast else { return new }
        new.title = say("Cast to a Device")
        new.cancel = say("Close")
        new.detail =
            if problem != nil { nil } else if rows.isEmpty {
                say("Looking for devices with Google Cast. They have to be in the same network as this Mac.")
            } else if casts == .site {
                say("The device plays this by itself, from the internet.")
            } else {
                say("The device shows this tab and plays its sound.")
            }
        new.other = casts.map { $0 == .site ? say("Cast the Whole Tab") : say("Cast Only the Video") }
        return new
    }

    private static func words(for state: Row.State) -> String {
        switch state {
        case .ready: ""
        case .connecting: say("Connecting…")
        case .casting: say("Click to stop")
        case .stopping: say("Ending…")
        case .failed: say("Did not work. Try again")
        }
    }
}

/// Signing in with a passkey, or choosing a device. The words for the first two kinds come from the engine, in the language of the person.
struct SheetCard: View {
    let shell: ShellModel
    let page: PageModel
    let sheet: PageModel.Sheet
    @State private var text = ""
    @State private var again = ""
    @State private var over: Int?

    private static let row: CGFloat = 40, code: CGFloat = 168, field: CGFloat = 40
    private static let mostRows = 5

    private var shown: PageSheet { sheet.shown }

    static func height(_ shown: PageSheet) -> CGFloat {
        var content: CGFloat = 0
        if !shown.rows.isEmpty { content += 12 + CGFloat(min(shown.rows.count, mostRows)) * row }
        if shown.code != nil { content += 12 + code }
        if let field = shown.field { content += 4 + (field == .newPin ? 2 : 1) * Self.field }
        return PageCardSize.height(detail: detail(shown), content: content)
    }

    static func detail(_ shown: PageSheet) -> String {
        var lines = [problem(shown), shown.detail].compactMap(\.self).filter { !$0.isEmpty }
        if shown.staysHere == true { lines.append(keptHere) }
        return lines.joined(separator: "\n")
    }

    /// Before the first one is made, and not after a Mac was lost.
    private static var keptHere: String {
        say(
            "Kept on this Mac only. It cannot be moved. If you lose this Mac, you need another way to sign in."
        )
    }

    private static func problem(_ shown: PageSheet) -> String? {
        switch shown.problem {
        case "bluetoothOff": say("Bluetooth is off. Turn it on in Control Center or System Settings.")
        case "bluetoothForbidden": say("macOS does not let Nua use Bluetooth. You can change that in System Settings.")
        case "networkForbidden":
            say(
                "Nua needs your yes in macOS to look for devices in your network. You can give it in System Settings, under Privacy & Security > Local Network."
            )
        case let words: words
        }
    }

    private var symbol: String {
        if shown.problem?.isEmpty == false { return "exclamationmark.triangle" }
        return switch shown.kind {
        case .passkey: "person.badge.key.fill"
        case .device: "cable.connector"
        case .cast: "tv"
        }
    }

    private var accept: String? {
        if shown.kind == .passkey { return shown.accept }
        return ["bluetoothForbidden", "networkForbidden"].contains(shown.problem) ? say("Open System Settings") : nil
    }
    private var canAccept: Bool {
        guard shown.kind == .passkey else { return true }
        // A security key wants at least four signs.
        let isTyped = shown.field == nil || (text.count >= 4 && (shown.field == .pin || text == again))
        return shown.canAccept == true && isTyped
    }

    var body: some View {
        PageCard(title: shown.title, detail: Self.detail(shown), help: shown.title, cutsTitle: .middle) {
            PageCardSign(symbol: symbol)
        } content: {
            if let code = shown.code { QRCode(text: code).frame(maxWidth: .infinity).frame(height: Self.code).padding(.top, 12) }
            if !shown.rows.isEmpty { rows.padding(.top, 12) }
            if let field = shown.field { fields(field).padding(.top, 4) }
        } buttons: {
            if let other = shown.other {
                Button(other == "again" ? say("Look Again") : other) { answer(.other) }.buttonStyle(.quiet)
            }
            Spacer(minLength: 0)
            if shown.isBusy == true { ProgressView().controlSize(.small).accessibilityLabel(say("Working")) }
            Button(shown.cancel ?? say("Cancel")) { answer(.cancel) }.buttonStyle(.quiet)
            if let accept {
                Button(accept) { answer(.accept(Secret(text))) }.buttonStyle(.main).disabled(!canAccept)
            }
        }
        .onExitCommand { answer(.cancel) }
        .onChange(of: shown.title) { (text, again) = ("", "") }
        .accessibilityLabel(shown.title)
    }

    private var rows: some View {
        FadingScroll {
            VStack(spacing: 0) {
                ForEach(Array(shown.rows.enumerated()), id: \.offset) { index, row in
                    Button {
                        answer(.row(index))
                    } label: {
                        HStack(spacing: 10) {
                            Sign(Self.symbol(of: row.kind)).foregroundStyle(Theme.symbol).frame(width: 20).accessibilityHidden(
                                true)
                            Text(row.title).words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            Text(row.isConnected == true ? say("Connected") : row.detail).words(12).foregroundStyle(Theme.quiet)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10).frame(height: Self.row)
                        .background(Rounded(Theme.buttonRadius).fill(over == index ? Theme.hover : .clear)).contentShape(
                            Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointed { over = $0 ? index : nil }
                }
            }
        }
        .frame(height: CGFloat(min(shown.rows.count, Self.mostRows)) * Self.row)
    }

    @ViewBuilder
    private func fields(_ field: PageSheet.Field) -> some View {
        SecureField(field == .pin ? say("PIN") : say("New PIN"), text: $text).textFieldStyle(.plain).quietField(height: 32)
            .frame(height: Self.field).onSubmit { if canAccept { answer(.accept(Secret(text))) } }
        if field == .newPin {
            SecureField(say("New PIN again"), text: $again).textFieldStyle(.plain).quietField(height: 32)
                .frame(height: Self.field).onSubmit { if canAccept { answer(.accept(Secret(text))) } }
        }
    }

    private static func symbol(of kind: PageSheet.Row.Kind) -> String {
        switch kind {
        case .phone: "iphone"
        case .key: "key.horizontal"
        case .mac: "touchid"
        case .passkey: "person.badge.key"
        case .password: "key"
        case .device: "cable.connector"
        case .screen: "tv"
        case .speaker: "hifispeaker"
        }
    }

    private func answer(_ answer: PageSheet.Answer) {
        // Chromium has no way there.
        if shown.kind == .cast, case .accept = answer {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
            return shell.answer(sheet, of: page, .cancel)
        }
        shell.answer(sheet, of: page, answer)
    }
}

/// Dark on light in every theme, because a camera reads it.
private struct QRCode: View {
    let text: String

    var body: some View {
        if let image = Self.image(text) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                .accessibilityLabel(say("Code for the camera of your phone"))
        }
    }

    private static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else {
            return nil
        }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}
