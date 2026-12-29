import SelancarCore
import SelancarEngine
import SwiftUI

/// How pages are shown, for all profiles. Only an engine with `choices` can do it.
enum PageChoices {
    static let changed = Signal()

    static var checksSpelling: Bool {
        get { Preferences.store.object(forKey: "checksSpelling") as? Bool ?? true }
        set {
            Preferences.store.set(newValue, forKey: "checksSpelling")
            changed()
        }
    }

    /// In points. 0 for as small as the site wants.
    static var smallestText: Int {
        get { Preferences.store.integer(forKey: "smallestText") }
        set {
            Preferences.store.set(newValue, forKey: "smallestText")
            changed()
        }
    }

    static var secureFirst: SecureFirst {
        get { (Preferences.store.object(forKey: "secureFirst") as? Int).flatMap(SecureFirst.init) ?? .unusual }
        set {
            Preferences.store.set(newValue.rawValue, forKey: "secureFirst")
            changed()
        }
    }

    static var names: NameChoice {
        get {
            Preferences.store.data(forKey: "secureNames").flatMap { try? JSONDecoder().decode(NameChoice.self, from: $0) }
                ?? NameChoice()
        }
        set {
            Preferences.store.set(try? JSONEncoder().encode(newValue), forKey: "secureNames")
            changed()
        }
    }

    /// Not at first: some sites need them to sign in.
    static var blocksOtherCookies: Bool {
        get { Preferences.store.bool(forKey: "blocksOtherCookies") }
        set {
            Preferences.store.set(newValue, forKey: "blocksOtherCookies")
            changed()
        }
    }

    static var asksNotToSell: Bool {
        get { Preferences.store.bool(forKey: "asksNotToSell") }
        set {
            Preferences.store.set(newValue, forKey: "asksNotToSell")
            changed()
        }
    }

    static var energySaver: EngineEnergySaver {
        get { (Preferences.store.object(forKey: "energySaver") as? Int).flatMap(EngineEnergySaver.init) ?? .low }
        set {
            Preferences.store.set(newValue.rawValue, forKey: "energySaver")
            changed()
        }
    }

    static func tell(_ engine: (any BrowserEngine)?) {
        guard let choices = engine?.choices else { return }
        choices.setSpelling(checksSpelling)
        choices.setSmallestText(smallestText)
        choices.setSecureFirst(secureFirst)
        _ = choices.setSecureNames(names.names)
        choices.setBlocksOtherCookies(blocksOtherCookies)
        choices.setAsksNotToSell(asksNotToSell)
        choices.setEnergySaver(energySaver)
    }
}

/// Part of General.
struct PageSettings: View {
    let engine: any BrowserEngine
    @State private var checksSpelling = PageChoices.checksSpelling
    @State private var smallest = PageChoices.smallestText

    var body: some View {
        if engine.choices != nil {
            Section(say("Pages")) {
                SwitchRow(title: say("Check spelling"), detail: say("Marks wrong words while you type"), isOn: checksSpelling) {
                    checksSpelling = $0
                    PageChoices.checksSpelling = $0
                }
                SettingPicker(say("Smallest text"), selection: $smallest) {
                    Text(say("As the site wants")).tag(0)
                    ForEach([10, 12, 14, 16, 18, 20], id: \.self) { Text(say("\($0) points")).tag($0) }
                }
                .onChange(of: smallest) { PageChoices.smallestText = smallest }
            }
        }
    }
}

/// Part of Privacy.
struct WarningSettings: View {
    let engine: any BrowserEngine
    @State private var first = PageChoices.secureFirst

    var body: some View {
        if engine.choices != nil {
            Section {
                SettingPicker(say("Before a page without encryption"), selection: $first) {
                    Text(say("Ask when it is unusual")).tag(SecureFirst.unusual)
                    Text(say("Always ask")).tag(SecureFirst.always)
                    Text(say("Do not ask")).tag(SecureFirst.never)
                }
                .onChange(of: first) { PageChoices.secureFirst = first }
                SettingRow(
                    say("Dangerous sites and files"),
                    SafeBrowsing.hasKey
                        ? say(
                            "Compared on this Mac with Google's list. It cannot be complete or free of errors: some dangerous sites are missing, and some good ones may be stopped"
                        )
                        : say("This build of Selancar has no list, so it cannot warn of them")
                ) {
                    Text(SafeBrowsing.hasKey ? say("Stopped") : say("Off")).foregroundStyle(Theme.quiet)
                }
            }
        }
    }
}

/// What sites learn about the person. Part of Privacy.
struct TracksSettings: View {
    let engine: any BrowserEngine
    let sites: SiteSettings
    @State private var blocks = PageChoices.blocksOtherCookies
    @State private var asks = PageChoices.asksNotToSell
    @State private var site = ""
    @State private var isWrong = false

    var body: some View {
        if engine.choices != nil {
            Section {
                SwitchRow(
                    title: say("Block cookies from other sites"),
                    detail: say(
                        "Sites inside a page do not know you there. Some sign-ins, comments and payments may stop working"),
                    isOn: blocks
                ) {
                    blocks = $0
                    PageChoices.blocksOtherCookies = $0
                }
                if blocks {
                    ForEach(sites.rules.withOtherCookies, id: \.self) { site in
                        SettingRow(site, say("Allowed on this site")) {
                            RemoveButton(name: site) {
                                sites.change { $0.blockOtherCookies(site) }
                                return { sites.change { $0.allowOtherCookies(site) } }
                            }
                        }
                    }
                    LabeledContent {
                        Button(say("Allow")) { add() }.disabled(site.isEmpty).accessibilityLabel(say("Allow on this site"))
                    } label: {
                        PromptField(say("Site"), text: $site, prompt: "shop.example.com").accessibilityLabel(say("Site"))
                            .onSubmit(add).foregroundStyle(isWrong ? Theme.warning : Theme.ink).quietField()
                    }
                    .onChange(of: site) { isWrong = false }
                }
                SwitchRow(
                    title: say("Ask sites not to sell my data"),
                    detail: say(
                        "Sends the Global Privacy Control signal. In some places sites must follow it, elsewhere many ignore it"),
                    isOn: asks
                ) {
                    asks = $0
                    PageChoices.asksNotToSell = $0
                }
            } footer: {
                if blocks {
                    Text(say("On an allowed site, everything inside its pages keeps its cookies.")).modifier(SettingsFooter())
                }
            }
        }
    }

    private func add() {
        if sites.change({ $0.allowOtherCookies(site) }) { site = "" } else { isWrong = true }
    }
}

/// Which sites open links that are no web pages. Part of Privacy, and only there once one does.
struct LinkOpenerSettings: View {
    let sites: SiteSettings

    var body: some View {
        let all = sites.rules.linkOpeners
        if !all.isEmpty {
            Section {
                ForEach(LinkKind.allCases.filter { all[$0] != nil }) { kind in
                    SettingRow(kind.title, say("Open with \(URL(string: all[kind] ?? "")?.siteName ?? "")")) {
                        Button(say("Use the Mac’s App")) { sites.change { $0.openLinks(kind, with: nil) } }
                            .accessibilityLabel("\(kind.title): \(say("Use the Mac’s App"))")
                    }
                }
            }
        }
    }
}

/// Part of Tabs.
struct EnergySettings: View {
    let engine: any BrowserEngine
    @State private var saver = PageChoices.energySaver

    var body: some View {
        if engine.choices != nil {
            Section {
                SettingPicker(say("Energy Saver"), selection: $saver) {
                    Text(say("Off")).tag(EngineEnergySaver.off)
                    Text(say("When the battery is low")).tag(EngineEnergySaver.low)
                    Text(say("Always on battery")).tag(EngineEnergySaver.battery)
                }
                .onChange(of: saver) { PageChoices.energySaver = saver }
            } footer: {
                Text(say("While it saves, pages move less smoothly and do less in the background.")).modifier(SettingsFooter())
            }
        }
    }
}

/// Which camera and microphone pages get. Part of Privacy.
struct DeviceSettings: View {
    let engine: any BrowserEngine
    @State private var devices = PageDevices()

    var body: some View {
        Section {
            picker(say("Camera"), \.cameras)
            picker(say("Microphone"), \.microphones)
        }
        .task(id: ObjectIdentifier(engine)) {
            // One can be plugged in while this is open.
            while !Task.isCancelled {
                devices = await engine.devices() ?? PageDevices()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder
    private func picker(_ title: String, _ list: WritableKeyPath<PageDevices, [PageDevices.Device]>) -> some View {
        // Nothing to choose with one, and nothing to say without any.
        if devices[keyPath: list].count > 1 {
            SettingPicker(title, selection: Binding(get: { devices[keyPath: list].first?.id ?? "" }, set: { choose($0, list) })) {
                ForEach(devices[keyPath: list]) { Text($0.name).tag($0.id) }
            }
        }
    }

    /// The first one is the one pages get.
    private func choose(_ id: String, _ list: WritableKeyPath<PageDevices, [PageDevices.Device]>) {
        engine.chooseDevice(id)
        devices[keyPath: list].sort { a, b in a.id == id && b.id != id }
    }
}
