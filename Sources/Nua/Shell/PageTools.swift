import SelancarCore
import SwiftUI

/// Over the page: find, saving a password and the rest in its right corner, what a site asks for below its icon, and a
/// passkey in the middle.
struct PageTools: View {
    let shell: ShellModel
    private static let width = PageCardSize.width
    private static let findHeight: CGFloat = 44

    /// A card stands over the page it is about. Beside a very narrow one it may reach over the next.
    private static func place(in area: CGRect, _ layout: ShellLayout) -> (right: CGFloat, width: CGFloat) {
        let width = max(0, min(Self.width, max(area.width - 24, min(300, layout.page.width - 24))))
        return (max(area.maxX - 12, layout.page.minX + 12 + width), width)
    }

    /// Where it takes clicks.
    static func frames(in layout: ShellLayout, shell: ShellModel) -> [CGRect] {
        let passkeys = passkeyFrames(in: layout, shell: shell).map(\.frame)
        return others(in: layout, shell: shell).filter { !isBehind($0, passkeys) } + passkeys
    }

    /// All but the passkeys.
    private static func others(in layout: ShellLayout, shell: ShellModel) -> [CGRect] {
        [
            frame(in: layout, shell: shell), captionsFrame(in: layout, shell: shell), airPlayFrame(in: layout, shell: shell),
            castingFrame(in: layout, shell: shell),
        ]
            + shell.siteAsks.filter { !shell.isCovered($0) }.map { siteFrame($0, in: layout, shell: shell) }
    }

    /// In the middle of the page that asks (the owner, 2026-12-30), or as near to it as the other cards leave room. Without
    /// room for both, the others wait until it is answered. A second passkey waits for the first one.
    static func passkeyFrames(in layout: ShellLayout, shell: ShellModel) -> [(ask: ShellModel.PasskeyAsk, frame: CGRect)] {
        let asks = shell.passkeysInView
        guard !asks.isEmpty else { return [] }
        let others = others(in: layout, shell: shell)
        return asks.reduce(into: []) { placed, ask in
            var area = shell.pageForTools(layout, ask.tab)
            let width = place(in: area, layout).width
            let size = CGSize(width: width, height: min(SheetCard.height(ask.sheet.shown), max(0, area.height - 24)))
            // A very narrow page has it reach over the next one, but never out of the sheet.
            if area.width < width + 24 {
                area.origin.x = min(max(area.midX - width / 2 - 12, layout.page.minX), layout.page.maxX - width - 24)
                area.size.width = width + 24
            }
            let room = area.insetBy(dx: 12, dy: 12), before = placed.map(\.frame)
            let frame =
                ShellLayout.middle(for: size, in: room, beside: others + before)
                ?? ShellLayout.middle(for: size, in: room, beside: before)
            if let frame { placed.append((ask, frame)) }
        }
    }

    private static func isBehind(_ frame: CGRect, _ passkeys: [CGRect]) -> Bool { passkeys.contains { $0.intersects(frame) } }

    static func siteFrame(_ ask: SiteAsk, in layout: ShellLayout, shell: ShellModel) -> CGRect {
        let size = CGSize(width: Self.width, height: ask.height)
        guard shell.peek != nil else { return layout.siteCard(for: ask.tab, size: size) }
        // The small window over the page has no bar with an icon.
        let area = shell.pageForTools(layout, ask.tab)
        return CGRect(x: area.minX + 12, y: area.minY + 12, width: min(size.width, area.width - 24), height: size.height)
    }

    /// Those in the right corner of the active page.
    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        let area = shell.pageForTools(layout, shell.store.activeID)
        let hasFind = shell.find.isOpen && shell.view == .page
        let asked = shell.passwordQuestion?.question
        let height = max(0, area.height - 24)
        let heights =
            [
                hasFind ? findHeight : nil, showsAloud(shell) ? ReadAloudCard.height : nil,
                shell.showsReaderPanel ? ReaderCard.height : nil,
                shell.showsTranslation ? min(TranslationCard.height(shell), height) : nil,
                shell.selectedTranslation.map { min(SelectedTranslationCard.height($0), height) },
                asked.map(PasswordCard.height),
                shell.formQuestion.map { FormCard.height($0.question) },
                shell.sheetInView.map { min(SheetCard.height($0.sheet.shown), height) },
                shell.applePairing.map(AppleCodeCard.height),
                shell.extensionQuestion.map { min(ExtensionCard.height($0), height) },
            ].compactMap { $0 } + MacroCards.heights(shell, limit: height)
        guard !heights.isEmpty else { return .zero }
        let sum = heights.reduce(0, +) + CGFloat(heights.count - 1) * 8
        let place = place(in: area, layout)
        return CGRect(x: place.right - place.width, y: area.minY + 12, width: place.width, height: min(sum, height))
    }

    /// It stays in view with other tabs, because it goes on being heard.
    private static func showsAloud(_ shell: ShellModel) -> Bool { shell.aloud.isOn && shell.view == .page }

    /// Captions stand at the lower edge of their page, as in a film.
    static func captionsFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.showsCaptions else { return .zero }
        let area = shell.pageForTools(layout, shell.store.activeID)
        let width = min(LiveCaptionsCard.size.width, max(area.width - 48, 0))
        let height = min(LiveCaptionsCard.size.height, max(area.height - 48, 0))
        return CGRect(x: area.midX - width / 2, y: area.maxY - 24 - height, width: width, height: height)
    }

    /// Above the captions, when both are there.
    static func airPlayFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.showsAirPlay else { return .zero }
        let area = shell.pageForTools(layout, shell.store.activeID), captions = captionsFrame(in: layout, shell: shell)
        let size = AirPlayCard.size(shell.airPlay.state), width = min(size.width, max(area.width - 48, 0))
        let bottom = captions.isEmpty ? area.maxY - 24 : captions.minY - 8
        return CGRect(x: area.midX - width / 2, y: bottom - size.height, width: width, height: size.height)
    }

    /// Above both.
    static func castingFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.showsCasting else { return .zero }
        let area = shell.pageForTools(layout, shell.store.activeID)
        let below = [airPlayFrame(in: layout, shell: shell), captionsFrame(in: layout, shell: shell)].first { !$0.isEmpty }
        let size = CastingCard.size(shell.space.castings.count), width = min(size.width, max(area.width - 48, 0))
        let bottom = below.map { $0.minY - 8 } ?? area.maxY - 24
        return CGRect(x: area.midX - width / 2, y: bottom - size.height, width: width, height: size.height)
    }

    var body: some View {
        let _ = WorkCount.built("PageTools")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            let area = shell.pageForTools(layout, shell.store.activeID), place = Self.place(in: area, layout)
            let passkeys = Self.passkeyFrames(in: layout, shell: shell), taken = passkeys.map(\.frame)
            ForEach(passkeys, id: \.ask.id) { ask, place in
                SheetCard(shell: shell, page: ask.page, sheet: ask.sheet)
                    .keepingPeopleSafe()
                    .frame(width: place.width, height: place.height)
                    .transition(entersInPlace)
                    .offset(x: place.minX, y: place.minY)
                    .transaction(value: shell.store.activeID) { $0.animation = nil }
            }
            // Before the others, so it comes first for the keyboard and VoiceOver too.
            ForEach(shell.siteAsks) { ask in
                let place = Self.siteFrame(ask, in: layout, shell: shell)
                let isCovered = shell.isCovered(ask) || Self.isBehind(place, taken)
                SiteAskCard(shell: shell, ask: ask)
                    .keepingPeopleSafe()
                    .frame(width: place.width, height: place.height)
                    .opacity(isCovered ? 0 : 1).allowsHitTesting(!isCovered).accessibilityHidden(isCovered)
                    .animation(shell.motion.fade, value: isCovered)
                    .transition(entersFromIcon)
                    .offset(x: place.minX, y: place.minY)
                    .transaction(value: shell.store.activeID) { $0.animation = nil }
            }
            if shell.showsCaptions {
                let place = Self.captionsFrame(in: layout, shell: shell)
                LiveCaptionsCard(shell: shell, captions: shell.liveCaptions)
                    .frame(width: place.width, height: place.height)
                    .waiting(Self.isBehind(place, taken))
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
            if shell.showsAirPlay {
                let place = Self.airPlayFrame(in: layout, shell: shell)
                AirPlayCard(shell: shell, airPlay: shell.airPlay)
                    .frame(width: place.width, height: place.height)
                    .waiting(Self.isBehind(place, taken))
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
            if shell.showsCasting {
                let place = Self.castingFrame(in: layout, shell: shell)
                CastingCard(shell: shell)
                    .frame(width: place.width, height: place.height)
                    .waiting(Self.isBehind(place, taken))
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
            VStack(spacing: 8) {
                if shell.find.isOpen, shell.view == .page {
                    FindBar(shell: shell).frame(height: Self.findHeight).transition(enters)
                }
                if Self.showsAloud(shell) {
                    ReadAloudCard(shell: shell).frame(height: ReadAloudCard.height).transition(enters)
                }
                if shell.showsReaderPanel {
                    ReaderCard(shell: shell).frame(height: ReaderCard.height).transition(enters)
                }
                if shell.showsTranslation {
                    TranslationCard(shell: shell).frame(height: min(TranslationCard.height(shell), max(0, area.height - 24)))
                        .transition(enters)
                }
                MacroCards(shell: shell, limit: max(0, area.height - 24)).transition(enters)
                if let asked = shell.selectedTranslation {
                    SelectedTranslationCard(shell: shell, asked: asked)
                        .frame(height: min(SelectedTranslationCard.height(asked), max(0, area.height - 24)))
                        .transition(enters)
                }
                if let (page, question) = shell.passwordQuestion {
                    PasswordCard(shell: shell, page: page, question: question).frame(height: PasswordCard.height(question))
                        .id(question.id).transition(enters)
                }
                if let (page, question) = shell.formQuestion {
                    FormCard(shell: shell, page: page, question: question).frame(height: FormCard.height(question))
                        .id(question.id).transition(enters)
                }
                if let (page, sheet) = shell.sheetInView {
                    SheetCard(shell: shell, page: page, sheet: sheet)
                        .frame(height: min(SheetCard.height(sheet.shown), max(0, area.height - 24)))
                        .id(sheet.id).transition(enters)
                }
                if let pairing = shell.applePairing {
                    AppleCodeCard(shell: shell, pairing: pairing).frame(height: AppleCodeCard.height(pairing)).transition(enters)
                }
                if let question = shell.extensionQuestion {
                    ExtensionCard(question: question) { shell.answer(question, $0) }
                        .frame(height: min(ExtensionCard.height(question), max(0, area.height - 24)))
                        .id(question.id).transition(enters)
                }
            }
            .keepingPeopleSafe()
            .frame(width: place.width)
            .waiting(Self.isBehind(Self.frame(in: layout, shell: shell), taken))
            // Another tab asks something else, or nothing, at once.
            .transaction(value: shell.store.activeID) { $0.animation = nil }
            .offset(x: place.right - place.width, y: area.minY + 12)
        }
    }

    private var entersInPlace: AnyTransition {
        shell.motion.effects == .reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.96))
    }

    /// As the panel of the site does.
    private var entersFromIcon: AnyTransition {
        shell.motion.effects == .reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading))
    }

    private var enters: AnyTransition {
        shell.motion.effects == .reduced ? .opacity : .opacity.combined(with: .offset(y: -8))
    }
}

extension View {
    /// Still there with all that was chosen in it, but neither to be seen nor to be used.
    fileprivate func waiting(_ waits: Bool) -> some View {
        opacity(waits ? 0 : 1).allowsHitTesting(!waits).accessibilityHidden(waits)
    }
}

/// Something a site waits for an answer to. It stands below the icon of the site, as the person expects it from other
/// browsers (the owner, 2026-12-27).
enum SiteAsk: Identifiable {
    case question(SiteQuestion), share(SiteShareQuestion), playback(PlaybackOffer)

    var id: String {
        switch self {
        case .question(let question): question.id.uuidString
        case .share(let asked): "\(asked.id)"
        case .playback(let offer): "\(offer.tab.text) \(offer.place)"
        }
    }
    var tab: TabID {
        switch self {
        case .question(let question): question.tab
        case .share(let asked): asked.tab
        case .playback(let offer): offer.tab
        }
    }
    var height: CGFloat {
        switch self {
        case .question(let question): QuestionCard.height(question)
        case .share: ShareCard.height
        case .playback(let offer): PlaybackCard.height(offer)
        }
    }
}

private struct SiteAskCard: View {
    let shell: ShellModel
    let ask: SiteAsk

    var body: some View {
        switch ask {
        case .question(let question): QuestionCard(shell: shell, question: question)
        case .share(let asked): ShareCard(shell: shell, asked: asked)
        case .playback(let offer): PlaybackCard(shell: shell, offer: offer)
        }
    }
}

extension ShellModel {
    /// One for each page in view. The next one of the same page comes after the answer.
    var siteAsks: [SiteAsk] {
        let all: [SiteAsk?] = [
            question.map { .question($0) }, shareQuestion.map { .share($0) }, playbackOfferInView.map { .playback($0) },
        ]
        return all.compactMap(\.self).reduce(into: []) { asks, ask in
            if !asks.contains(where: { $0.tab == ask.tab }) { asks.append(ask) }
        }
    }

    /// The panel of the site and the list of addresses have the same place. It waits behind them, with all that was chosen
    /// in it, and is back as soon as they close.
    func isCovered(_ ask: SiteAsk) -> Bool {
        ask.tab == store.activeID && (sitePanel.isOpen || bar.isOpen && bar.mode == .address)
    }

    /// Somebody who looks at the panel of the site sees that it asks for something.
    func makeRoomForAsk(of tab: TabID) {
        if tab == store.activeID, sitePanel.isOpen { closeSitePanel(returnsKeyboard: false) }
    }

    /// The page the cards are about: the one in front, or one of several side by side.
    func pageForTools(_ layout: ShellLayout, _ tab: TabID?) -> CGRect {
        let page = layout.page
        if peek != nil { return LinkPeekView.page(in: page.size).offsetBy(dx: page.minX, dy: page.minY) }
        return tab.flatMap { layout.split?.frames(in: page)[$0] } ?? page
    }
}

private struct FindBar: View {
    let shell: ShellModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let find = shell.find
        let isEmpty = find.text.isEmpty
        HStack(spacing: 2) {
            PromptField(say("Find in page"), text: Bindable(find).text, prompt: say("Find in page")).accessibilityLabel(
                say("Find in page")
            )
            .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink)
            .focused($isFocused)
            .autocorrectionDisabled()
            .onSubmit {
                shell.findNext(forward: !NSEvent.modifierFlags.contains(.shift))
                isFocused = true
            }
            .onExitCommand { shell.closeFind() }
            if let words = ShellModel.words(for: find.result), !isEmpty {
                Text(words).words(12).monospacedDigit().fixedSize()
                    .foregroundStyle(find.result?.isFound == false ? Theme.warning : Theme.quiet).padding(.horizontal, 6)
            }
            IconButton(symbol: "chevron.up", label: say("Find Previous"), keys: shell.keys(.findPrevious), iconSize: 11) {
                shell.findNext(forward: false)
            }.disabled(
                isEmpty)
            IconButton(symbol: "chevron.down", label: say("Find Next"), keys: shell.keys(.findNext), iconSize: 11) {
                shell.findNext(forward: true)
            }.disabled(
                isEmpty)
            IconButton(symbol: "xmark", label: say("Close Find"), keys: "esc", iconSize: 11) { shell.closeFind() }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onChange(of: find.text) { shell.findTyped() }
        .onChange(of: find.focus, initial: true) {
            isFocused = true
            // With the field in use already, typing replaces what is there.
            Task { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Find in page"))
    }
}

/// The page waits for the answer. It is never given by a key that was meant for the page. Both answers look the same:
/// Selancar does not say which one is right.
private struct QuestionCard: View {
    let shell: ShellModel
    let question: SiteQuestion

    static func height(_ question: SiteQuestion) -> CGFloat {
        PageCardSize.height(detail: detail(question), content: question.devices?.height ?? 0)
    }

    private static func detail(_ question: SiteQuestion) -> String { say("wants to \(question.phrase)") }

    var body: some View {
        PageCard(title: question.name, detail: Self.detail(question), help: question.site, cutsTitle: .head) {
            // The site asks, and not Selancar.
            if let icon {
                SitePicture(icon: icon, size: 32)
            } else {
                SiteTile(name: question.name, size: PageCardSize.icon)
            }
        } content: {
            if let devices = question.devices { QuestionDevicesView(devices: devices) }
        } buttons: {
            Button {
                shell.answer(question, false)
            } label: {
                Text(say("Don’t Allow")).frame(maxWidth: .infinity)
            }
            Button {
                shell.answer(question, true)
            } label: {
                Text(say("Allow")).frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(question.text)
    }

    /// The icon of the page only when the page itself asks, and not something of another site inside it.
    private var icon: NSImage? {
        let isPage = shell.store.tabs[question.tab]?.url?.host() == URL(string: question.site)?.host()
        return isPage ? shell.store.icon(of: question.tab) : shell.space.icons[question.name]
    }
}
