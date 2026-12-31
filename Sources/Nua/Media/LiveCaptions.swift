import AVFoundation
import SelancarCore
import SelancarEngine
import Speech
import SwiftUI

/// Turns what a page plays into words, on this Mac. macOS does it, and in tests something made up.
@MainActor protocol Captioner: AnyObject {
    /// As macOS names them, such as "en_US".
    func languages() async -> [String]
    /// macOS has to get the language from Apple first.
    func needsDownload(_ language: String) async throws -> Bool
    func download(_ language: String) async throws
    /// - Parameter heard: The words since the last final ones, and whether they are final now.
    func start(_ language: String, _ heard: @escaping (String, Bool) -> Void) async throws
    func hear(_ samples: [Float], rate: Double)
    func stop()
}

/// Captions for what one page plays: a video without subtitles, or the others in a call. They go nowhere and are not kept.
@Observable final class LiveCaptions {
    enum State: Equatable { case off, prepares, needsDownload, downloads, listens, failed(String) }
    private(set) var state = State.off
    private(set) var tab: TabID?
    private(set) var text = CaptionText()
    /// As macOS names it.
    private(set) var language = ""
    private(set) var languages: [String] = []
    var isOn: Bool { state != .off }

    @ObservationIgnored private let make: @MainActor () -> (any Captioner)?
    @ObservationIgnored private var captioner: (any Captioner)?
    @ObservationIgnored private var page: (any PageSoundSource)?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// What the person chose for a site, until Selancar ends: a call is seldom in the language of its page.
    @ObservationIgnored private var chosen: [String: String] = [:]
    @ObservationIgnored private var site: String?

    init(_ make: @escaping @MainActor () -> (any Captioner)? = LiveCaptions.ofThisMac) { self.make = make }

    static func ofThisMac() -> (any Captioner)? {
        if #available(macOS 26, *), SpeechTranscriber.isAvailable { return MacCaptioner() }
        return nil
    }

    /// - Parameter wanted: Languages it could be, the likeliest first.
    /// - Returns: False when this Mac cannot do it.
    func begin(_ page: any PageSoundSource, in tab: TabID, of site: String?, wanted: [String]) -> Bool {
        stop()
        self.site = site
        let wanted = [site.flatMap { chosen[$0] }].compactMap { $0 } + wanted
        guard let captioner = make() else { return false }
        (self.captioner, self.page, self.tab, state) = (captioner, page, tab, .prepares)
        work = Task {
            languages = await captioner.languages()
            guard !Task.isCancelled else { return }
            guard let found = CaptionText.language(wanted, among: languages) else {
                return state = .failed(say("macOS has no captions for this language. Choose another one"))
            }
            await listen(for: found)
        }
        return true
    }

    func choose(_ language: String) {
        if let site { chosen[site] = language }
        work?.cancel()
        quiet()
        state = .prepares
        work = Task { await listen(for: language) }
    }

    /// The person said yes to it.
    func download() {
        guard state == .needsDownload, let captioner else { return }
        state = .downloads
        let language = language
        work = Task {
            do {
                try await captioner.download(language)
                if !Task.isCancelled { await listen(for: language) }
            } catch {
                if !Task.isCancelled { state = .failed(say("The language could not be downloaded")) }
            }
        }
    }

    private func listen(for language: String) async {
        guard let captioner, let page else { return }
        (self.language, text) = (language, CaptionText())
        do {
            if try await captioner.needsDownload(language) {
                if !Task.isCancelled { state = .needsDownload }
                return
            }
            try await captioner.start(language) { [weak self] in self?.text.heard($0, isFinal: $1) }
            guard !Task.isCancelled else { return }
            state = .listens
            page.listen { [weak self] samples, rate in
                guard let self else { return }
                guard !samples.isEmpty else { return fail() }
                captioner.hear(samples, rate: rate)
            }
        } catch {
            if !Task.isCancelled { state = .failed(say("macOS could not start the captions")) }
        }
    }

    private func fail() {
        quiet()
        state = .failed(say("The sound of this page cannot be heard"))
    }

    private func quiet() {
        page?.listen(nil)
        captioner?.stop()
    }

    func stop() {
        guard isOn else { return }
        work?.cancel()
        quiet()
        (captioner, page, tab, work, state, text) = (nil, nil, nil, nil, .off, CaptionText())
    }
}

/// Apple's speech recognition of macOS 26. It works on the Mac alone and needs no permission, because it gets only the sound
/// that is handed to it.
@available(macOS 26, *)
final class MacCaptioner: Captioner {
    private var analyzer: SpeechAnalyzer?
    private var sound: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?

    func languages() async -> [String] {
        let all = await SpeechTranscriber.supportedLocales + DictationTranscriber.supportedLocales
        return Set(all.map(\.identifier)).sorted()
    }

    /// The first is made for long talk and knows fewer languages. The second knows Indonesian too.
    private func modules(_ language: String) async -> (any SpeechModule, AsyncThrowingStream<(String, Bool), any Error>) {
        let locale = Locale(identifier: language)
        let (stream, words) = AsyncThrowingStream<(String, Bool), any Error>.makeStream()
        func pass<Results: AsyncSequence & Sendable>(
            _ results: Results, _ read: @escaping @Sendable (Results.Element) -> (String, Bool)
        ) where Results.Element: Sendable {
            let task = Task {
                do {
                    for try await one in results { words.yield(read(one)) }
                    words.finish()
                } catch { words.finish(throwing: error) }
            }
            words.onTermination = { _ in task.cancel() }
        }
        if await SpeechTranscriber.supportedLocales.contains(where: { $0.identifier == language }) {
            let module = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: [])
            pass(module.results) { (String($0.text.characters), $0.isFinal) }
            return (module, stream)
        }
        let module = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults],
            attributeOptions: [])
        pass(module.results) { (String($0.text.characters), $0.isFinal) }
        return (module, stream)
    }

    func needsDownload(_ language: String) async throws -> Bool {
        let (module, _) = await modules(language)
        return try await AssetInventory.assetInstallationRequest(supporting: [module]) != nil
    }

    func download(_ language: String) async throws {
        let (module, _) = await modules(language)
        try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
    }

    func start(_ language: String, _ heard: @escaping (String, Bool) -> Void) async throws {
        stop()
        let (module, words) = await modules(language)
        let analyzer = SpeechAnalyzer(modules: [module])
        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        let (stream, sound) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(100))
        try await analyzer.start(inputSequence: stream)
        (self.analyzer, self.sound) = (analyzer, sound)
        results = Task {
            do { for try await (text, isFinal) in words { heard(text, isFinal) } } catch {}
        }
    }

    func hear(_ samples: [Float], rate: Double) {
        guard let sound, let format, let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let given = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(samples.count)),
            let room = given.floatChannelData?[0]
        else { return }
        given.frameLength = given.frameCapacity
        room.update(from: samples, count: samples.count)
        if converter?.inputFormat != from { converter = AVAudioConverter(from: from, to: format) }
        let count = AVAudioFrameCount(Double(samples.count) * format.sampleRate / rate) + 32
        guard let converter, let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = given
        converter.convert(to: made, error: nil) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        if made.frameLength > 0 { sound.yield(AnalyzerInput(buffer: made)) }
    }

    func stop() {
        results?.cancel()
        sound?.finish()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        (analyzer, sound, results, converter) = (nil, nil, nil, nil)
    }
}

extension ShellModel {
    var canCaption: Bool { liveCaptions.isOn || view == .page && store.activePage?.engine is any PageSoundSource }
    /// Only over their own page. In other tabs they go on being written, and wait there.
    var showsCaptions: Bool { liveCaptions.isOn && view == .page && liveCaptions.tab == store.activeID }

    func toggleLiveCaptions() {
        guard !liveCaptions.isOn else { return withAnimation(motion.fade) { liveCaptions.stop() } }
        guard let id = store.activeID, let page = store.activePage, let engine = page.engine as? any PageSoundSource else {
            return
        }
        let wanted = [page.itself.language].compactMap { $0 } + Locale.preferredLanguages
        guard withAnimation(motion.fade, { liveCaptions.begin(engine, in: id, of: page.url?.host(), wanted: wanted) }) else {
            return notify(Notice(text: say("Live Captions need macOS 26 or newer"), kind: "captions"))
        }
        followCaptions(id, page, on: page.url?.host())
    }

    /// They end with their page: another site, or a closed or sleeping tab.
    private func followCaptions(_ id: TabID, _ page: PageModel, on host: String?) {
        guard liveCaptions.tab == id else { return }
        let isThere = withObservationTracking {
            store.models[id]?.page === page && page.url?.host() == host && liveCaptions.isOn
        } onChange: { [weak self] in
            Task { @MainActor in self?.followCaptions(id, page, on: host) }
        }
        if !isThere { liveCaptions.stop() }
    }
}

/// The words at the lower edge of the page, with the language and a way to end them.
struct LiveCaptionsCard: View {
    let shell: ShellModel
    let captions: LiveCaptions
    static let size = CGSize(width: 620, height: 104)

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                switch captions.state {
                case .needsDownload:
                    VStack(alignment: .leading, spacing: 8) {
                        words(say("Captions in \(Self.name(captions.language)) need a download from Apple."))
                        Button(say("Download")) { captions.download() }.buttonStyle(.quiet)
                    }
                case .downloads: words(say("Downloading \(Self.name(captions.language))…"))
                case .failed(let problem): words(problem)
                case .listens where !captions.text.isEmpty: spoken
                default: words(say("Listening…")).foregroundStyle(Theme.quiet)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .trailing, spacing: 4) {
                IconButton(symbol: "xmark", label: say("End Live Captions"), size: 28, iconSize: 11) {
                    shell.toggleLiveCaptions()
                }
                if captions.languages.count > 1 {
                    Menu {
                        Picker(
                            say("Language"),
                            selection: Binding {
                                captions.language
                            } set: {
                                captions.choose($0)
                            }
                        ) {
                            ForEach(captions.languages, id: \.self) { Text(Self.name($0)).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Sign("globe").font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(width: 28, height: 28)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .hoverLabel(say("Language of the Captions")).accessibilityLabel(say("Language of the Captions"))
                    .accessibilityValue(Self.name(captions.language))
                }
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Live Captions"))
    }

    /// The newest words stand below, and older ones leave at the top.
    private var spoken: some View {
        Text(captions.text.words).words(16).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .clipped()
    }

    private func words(_ text: String) -> some View {
        Text(text).words(14).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
    }

    static func name(_ language: String) -> String {
        Language.current.locale.localizedString(forIdentifier: language) ?? language
    }
}
