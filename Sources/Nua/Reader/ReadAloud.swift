import AVFoundation
import SelancarCore
import SelancarEngine
import SwiftUI

/// What says a text. The voices of the Mac do, and in tests something that makes no sound.
@MainActor protocol Speaker: AnyObject {
    /// At which letter it is now, or that it came to the end. Nothing comes for a text that was stopped.
    var said: (SpeakerEvent) -> Void { get set }
    func say(_ text: String, voice: String?, rate: Float)
    func hold()
    func goOn()
    func stop()
}

enum SpeakerEvent { case at(Int), end }

/// Reads an article or selected text aloud, on this Mac. Nothing of it leaves the Mac or is kept.
@Observable final class ReadAloud {
    private(set) var text: SpokenText?
    private(set) var title = ""
    private(set) var isHeld = false
    private(set) var pace = Preferences.readingPace
    /// The base of the language, such as "en".
    private(set) var language = ""
    var isOn: Bool { text != nil }
    /// Counts what was begun, so that nobody ends the wrong one.
    @ObservationIgnored private(set) var count = 0

    @ObservationIgnored private let speaker: any Speaker
    /// The piece that is read is another one now, or none.
    @ObservationIgnored var marks: (Int?) -> Void = { _ in }
    /// Where the voice was put on again within the piece, because of another pace.
    @ObservationIgnored private var start = 0
    /// Two windows never speak at once.
    private static weak var speaking: ReadAloud?

    init(speaker: any Speaker = MacSpeaker()) {
        self.speaker = speaker
        speaker.said = { [weak self] in self?.heard($0) }
    }

    func begin(_ text: SpokenText, title: String, language: String) {
        if Self.speaking !== self { Self.speaking?.stop() }
        Self.speaking = self
        count += 1
        (self.text, self.title, self.language, isHeld) = (text, title, language, false)
        speak()
    }

    func toggle() {
        guard isOn else { return }
        isHeld.toggle()
        if isHeld { speaker.hold() } else { speaker.goOn() }
    }

    func skip(forward: Bool) {
        guard var text else { return }
        if forward { guard text.goOn() else { return stop() } } else { text.goBack() }
        self.text = text
        speak()
    }

    func set(_ pace: ReadingPace) {
        self.pace = pace
        Preferences.readingPace = pace
        speak()
    }

    func set(voice: String) {
        Preferences.readingVoices[language] = voice
        speak()
    }

    func stop() {
        guard isOn else { return }
        speaker.stop()
        (text, isHeld) = (nil, false)
        marks(nil)
    }

    private func speak() {
        guard let text else { return }
        isHeld = false
        start = text.offset
        marks(text.piece.block)
        speaker.say(text.rest, voice: voice?.identifier, rate: pace.rate)
    }

    private func heard(_ event: SpeakerEvent) {
        switch event {
        case .at(let place): text?.spoke(to: start + place)
        case .end: skip(forward: true)
        }
    }

    // MARK: Voices

    /// Those for this language, the best first and without the ones that are a joke.
    var voices: [AVSpeechSynthesisVoice] { Self.voices(for: language) }

    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { PageLanguage.base($0.language) == language && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { ($1.quality.rawValue, $0.name) < ($0.quality.rawValue, $1.name) }
    }

    /// The person's choice, or what macOS takes for the language.
    var voice: AVSpeechSynthesisVoice? {
        if let chosen = Preferences.readingVoices[language].flatMap(AVSpeechSynthesisVoice.init(identifier:)) { return chosen }
        let mine = Locale.preferredLanguages.first { PageLanguage.base($0) == language }
        return mine.flatMap(AVSpeechSynthesisVoice.init(language:)) ?? AVSpeechSynthesisVoice(language: language) ?? voices.first
    }
}

extension Preferences {
    static var readingPace: ReadingPace {
        get { ReadingPace(rawValue: store.double(forKey: "readingPace")) ?? .usual }
        set { store.set(newValue.rawValue, forKey: "readingPace") }
    }
    /// For each language the voice the person chose.
    static var readingVoices: [String: String] {
        get { store.dictionary(forKey: "readingVoices") as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: "readingVoices") }
    }
}

final class MacSpeaker: NSObject, Speaker, AVSpeechSynthesizerDelegate {
    var said: (SpeakerEvent) -> Void = { _ in }
    /// Made when somebody listens: macOS starts a service for it.
    private lazy var voice = {
        let voice = AVSpeechSynthesizer()
        voice.delegate = self
        return voice
    }()
    private var now: AVSpeechUtterance?

    func say(_ text: String, voice name: String?, rate: Float) {
        stop()
        let next = AVSpeechUtterance(string: text)
        next.voice = name.flatMap(AVSpeechSynthesisVoice.init(identifier:))
        next.rate = rate
        now = next
        voice.speak(next)
    }

    func hold() { voice.pauseSpeaking(at: .immediate) }
    func goOn() { voice.continueSpeaking() }
    func stop() {
        guard now != nil else { return }
        now = nil
        voice.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(
        _ voice: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance
    ) { tell(.at(range.location), of: ObjectIdentifier(utterance)) }

    nonisolated func speechSynthesizer(_ voice: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        tell(.end, of: ObjectIdentifier(utterance))
    }

    private nonisolated func tell(_ event: SpeakerEvent, of utterance: ObjectIdentifier) {
        Task { @MainActor in if now.map(ObjectIdentifier.init) == utterance { said(event) } }
    }
}

extension ShellModel {
    private var readable: (any PageActions)? { view == .page ? store.activePage?.engine as? any PageActions : nil }
    var canReadAloud: Bool { aloud.isOn || readable != nil && store.activePage?.failure == nil }

    /// The command: selected text, or else the article. While something is read it ends it.
    func toggleReadAloud() {
        guard !aloud.isOn else { return aloud.stop() }
        guard let id = store.activeID, let page = store.activePage, let actions = readable else { return }
        Task {
            if await readSelection(of: actions, in: page, id) { return }
            let isReader = page.origin != nil
            let answer = try? await actions.run(isReader ? ReaderScript.spokenHere : ReaderScript.spokenOnPage, [:])
            guard store.activePage === page else { return }
            guard let found = PageReader.decode(ReaderScript.Spoken.self, answer),
                let text = SpokenText(title: found.title, blocks: found.blocks)
            else {
                return notify(
                    Notice(text: say("There is no article on this page. Select some text to hear it"), kind: "aloud"))
            }
            begin(text, title: found.title, said: found.language, in: page, id)
        }
    }

    /// For the menu of a right click on selected text.
    func aloudMenu() -> [NSMenuItem] {
        guard readable != nil else { return [] }
        return [.doing(say("Read Aloud")) { [weak self] in self?.readSelectionAloud() }]
    }

    func readSelectionAloud() {
        guard let id = store.activeID, let page = store.activePage, let actions = readable else { return }
        Task { _ = await readSelection(of: actions, in: page, id) }
    }

    private func readSelection(of actions: any PageActions, in page: PageModel, _ id: TabID) async -> Bool {
        let words: String
        if let paper = await (actions as? any PaperPage)?.paper(withText: false) {
            words = paper.marked
        } else {
            let answer = try? await actions.run(PageScript.selection, [:])
            words = PageReader.decode(PageReader.Selection.self, answer)?.text ?? ""
        }
        guard store.activePage === page, let text = SpokenText(selected: words) else { return false }
        begin(text, title: text.piece.text, said: page.itself.language, in: page, id)
        return true
    }

    private func begin(_ text: SpokenText, title: String, said: String?, in page: PageModel, _ id: TabID) {
        let sample = text.pieces.lazy.map(\.text).prefix(8).joined(separator: " ")
        let language =
            PageLanguage.of(sample, said: said) ?? said.map(PageLanguage.base) ?? PageLanguage.base(Language.current.code)
        guard !ReadAloud.voices(for: language).isEmpty else {
            return notify(
                Notice(
                    text: say("This Mac has no voice for \(PageLanguage.name(language)). System Settings can add one"),
                    kind: "aloud"))
        }
        aloud.marks = { [weak self] in self?.mark($0, in: id) }
        withAnimation(motion.fade) { aloud.begin(text, title: title, language: language) }
        follow(id, page.url, aloud.count)
    }

    /// Only the reader shows where the voice is. A page is never changed for it.
    private func mark(_ block: Int?, in id: TabID) {
        guard let page = store.models[id]?.page, page.origin != nil, let reader = page.engine as? any PageActions else { return }
        Task { _ = try? await reader.run(ReaderScript.markSpoken, ["block": block ?? -1]) }
    }

    /// It ends with its page: another address, or a closed or sleeping tab. The reader of the same article is no other page.
    private func follow(_ id: TabID, _ url: URL?, _ count: Int) {
        guard aloud.count == count else { return }
        func place(_ url: URL?) -> String? { url?.absoluteString.split(separator: "#").first.map(String.init) }
        let isThere = withObservationTracking {
            let page = store.models[id]?.page
            return page != nil && place(page?.url) == place(url) && aloud.isOn
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow(id, url, count) }
        }
        if !isThere { aloud.stop() }
    }
}

/// Play, pause, one part on or back, how fast, and which voice.
struct ReadAloudCard: View {
    let shell: ShellModel
    static let height: CGFloat = 44

    var body: some View {
        let aloud = shell.aloud
        HStack(spacing: 2) {
            IconButton(symbol: "backward.fill", label: say("Back"), iconSize: 11) { aloud.skip(forward: false) }
            IconButton(
                symbol: aloud.isHeld ? "play.fill" : "pause.fill", label: aloud.isHeld ? say("Go On Reading") : say("Pause"),
                iconSize: 13
            ) { aloud.toggle() }
            IconButton(symbol: "forward.fill", label: say("Next Paragraph"), iconSize: 11) { aloud.skip(forward: true) }
            Text(aloud.title).words(13).foregroundStyle(Theme.ink).lineLimit(1).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Picker(
                    say("Speed"),
                    selection: Binding {
                        aloud.pace
                    } set: {
                        aloud.set($0)
                    }
                ) {
                    ForEach(ReadingPace.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
                }
                .pickerStyle(.inline)
                if aloud.voices.count > 1 {
                    Picker(
                        say("Voice"),
                        selection: Binding {
                            aloud.voice?.identifier ?? ""
                        } set: {
                            aloud.set(voice: $0)
                        }
                    ) {
                        ForEach(aloud.voices, id: \.identifier) { Text($0.name).tag($0.identifier) }
                    }
                    .pickerStyle(.menu)
                }
            } label: {
                Text(Self.name(aloud.pace)).words(12, .medium).monospacedDigit().foregroundStyle(Theme.quiet)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().padding(.horizontal, 6)
            .accessibilityLabel(say("Speed and Voice"))
            .accessibilityValue(Self.name(aloud.pace))
            IconButton(symbol: "xmark", label: say("Stop Reading"), iconSize: 11) {
                withAnimation(shell.motion.fade) { aloud.stop() }
            }
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Read Aloud"))
    }

    private static func name(_ pace: ReadingPace) -> String {
        pace.rawValue.formatted(.number.locale(Language.current.locale)) + "×"
    }
}
