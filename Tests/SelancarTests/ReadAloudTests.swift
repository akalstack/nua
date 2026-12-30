import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

extension AppTests {
    /// Reading aloud, captions and the words in a picture. No test makes a sound or downloads anything.
    @Suite struct ReadAloudTests {
        final class Quiet: Speaker {
            var said: (SpeakerEvent) -> Void = { _ in }
            var texts: [String] = [], rates: [Float] = []
            var isHeld = false
            func say(_ text: String, voice: String?, rate: Float) {
                texts.append(text)
                rates.append(rate)
            }
            func hold() { isHeld = true }
            func goOn() { isHeld = false }
            func stop() {}
        }

        @Test func `each piece follows the last, another pace begins at the word, and the end is the end`() throws {
            let speaker = Quiet(), aloud = ReadAloud(speaker: speaker)
            defer { aloud.set(.usual) }
            var marks: [Int?] = []
            aloud.marks = { marks.append($0) }
            aloud.begin(try #require(SpokenText(blocks: ["The boats leave.", "The tide comes."])), title: "", language: "en")
            speaker.said(.at(4))
            aloud.set(.fast)
            #expect(speaker.texts.last == "boats leave." && speaker.rates.last == ReadingPace.fast.rate)
            speaker.said(.at(6))
            aloud.set(.fast)
            #expect(speaker.texts.last == "leave.", "counted from the beginning of the piece")
            aloud.toggle()
            #expect(speaker.isHeld && aloud.isHeld)
            aloud.toggle()
            speaker.said(.end)
            #expect(speaker.texts.last == "The tide comes.")
            speaker.said(.end)
            #expect(!aloud.isOn && marks.last == .some(nil))
        }

        @Test func `the article is read, marked in the reader, and ends with its page`() async throws {
            let speaker = Quiet()
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.aloud = ReadAloud(speaker: speaker)
            window.setContentSize(CGSize(width: 1100, height: 760))
            let pages = PretendAI.shared.pages
            let id = shell.store.open(pages.appending(path: "articles/plain"), from: .keyboard)
            try await until("the article") { shell.store.models[id]?.page?.isArticle == true }
            shell.toggleReadAloud()
            try await until("the voice") { shell.aloud.isOn }
            let first = speaker.texts
            #expect(await shell.store.openReader(id))
            #expect(shell.aloud.isOn, "the reader shows the same article")
            shell.aloud.skip(forward: true)
            let reader = try #require(shell.store.activePage?.engine as? any PageActions)
            let words = "const h = CSS.highlights.get('selancar-spoken'); return h ? [...h][0].toString().trim() : '';"
            var marked = ""
            try await until("the mark") {
                marked = (try? await reader.run(words, [:])) ?? ""
                return !marked.isEmpty
            }
            #expect(marked.split(whereSeparator: \.isWhitespace).joined(separator: " ") == speaker.texts.last && !first.isEmpty)
            shell.store.close(id, from: .keyboard)
            try await until("silence") { !shell.aloud.isOn }
        }

        // MARK: Captions

        final class SoundPage: BlankPage, @MainActor PageSoundSource {
            var heard: (([Float], Double) -> Void)?
            func listen(_ heard: (([Float], Double) -> Void)?) { self.heard = heard }
        }

        final class Hearing: Captioner {
            var known = ["en_US", "id_ID"], missing: Set<String> = [], begun: [String] = [], samples = 0, isStopped = false
            var heard: (String, Bool) -> Void = { _, _ in }
            func languages() async -> [String] { known }
            func needsDownload(_ language: String) async throws -> Bool { missing.contains(language) }
            func download(_ language: String) async throws { missing.remove(language) }
            func start(_ language: String, _ heard: @escaping (String, Bool) -> Void) async throws {
                begun.append(language)
                self.heard = heard
            }
            func hear(_ samples: [Float], rate: Double) { self.samples += samples.count }
            func stop() { isStopped = true }
        }

        @Test func `captions ask before a language is fetched, and stop listening at the end`() async throws {
            let hearing = Hearing(), page = SoundPage(), captions = LiveCaptions { hearing }
            hearing.missing = ["id_ID"]
            #expect(captions.begin(page, in: TabID(), of: "meet.example", wanted: ["id"]))
            try await until("the question") { captions.state == .needsDownload }
            #expect(page.heard == nil && hearing.begun.isEmpty, "nothing is heard before the yes")
            captions.download()
            try await until("listening") { captions.state == .listens }
            page.heard?([0, 0.5], 16000)
            hearing.heard("Selamat pagi", true)
            #expect(hearing.samples == 2 && captions.text.words == "Selamat pagi")
            captions.choose("en_US")
            try await until("the other language") { hearing.begun.last == "en_US" && captions.state == .listens }
            captions.stop()
            #expect(page.heard == nil && hearing.isStopped && !captions.isOn && captions.text.isEmpty)
            #expect(captions.begin(page, in: TabID(), of: "meet.example", wanted: ["id"]))
            try await until("what was chosen for the site") { hearing.begun.count == 3 }
            #expect(hearing.begun.last == "en_US")
            page.heard?([], 0)
            #expect(captions.state == .failed(say("The sound of this page cannot be heard")) && page.heard == nil)
        }

        // MARK: Words in a picture

        @Test func `a part of macOS that never answers is not waited for`() async {
            let start = ContinuousClock.now
            let nothing = await PictureText.withLimit(.milliseconds(50)) {
                await withCheckedContinuation { (waiting: CheckedContinuation<Void, Never>) in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { waiting.resume() }
                }
                return "too late"
            }
            #expect(nothing == nil && ContinuousClock.now - start < .seconds(4))
            #expect(await PictureText.withLimit(.seconds(60)) { "at once" } == "at once")
        }

        @Test func `the simple recognition helps when Live Text finds nothing`() async {
            func found(_ live: String?, _ simple: String?) async -> String? {
                await PictureText.words(live: { live }, simple: { simple })
            }
            let answers = [
                await found("Boats", "8oats"), await found("", "Boats"), await found(nil, "Boats"),
                // Nothing to read, and nobody could look.
                await found("", ""), await found("", nil), await found(nil, ""), await found(nil, nil),
            ]
            #expect(answers == ["Boats", "Boats", "Boats", "", "", nil, nil])
        }

        @Test func `the words of a picture are copied`() async throws {
            let (shell, _) = testWindow()
            let board = NSPasteboard(name: .init("words of a picture"))
            func picture(_ text: String) -> CGImage? {
                let image = NSImage(size: CGSize(width: 600, height: 200), flipped: false) { area in
                    NSColor.white.setFill()
                    area.fill()
                    text.draw(
                        in: area.insetBy(dx: 20, dy: 20),
                        withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
                    return true
                }
                return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            await shell.copyText(from: { picture("Boats leave\nat seven") }, to: board)
            // Live Text may join lines that belong together, and the simple way keeps them apart.
            let words = board.string(forType: .string)
            #expect(words?.split(whereSeparator: \.isWhitespace).joined(separator: " ") == "Boats leave at seven")
            // Live Text says that there are no words while macOS prepares its files again. Then this one has them.
            let boats = try #require(picture("Boats leave"))
            #expect(await PictureText.readSimply(boats)?.trimmed == "Boats leave")
            // What each of them finds in an empty picture depends on what macOS has ready.
            await shell.copyText(from: { boats }, to: board) { _ in "" }
            #expect(shell.notice?.text == say("No text was found in this picture"))
            await shell.copyText(from: { boats }, to: board) { _ in nil }
            #expect(shell.notice?.text == say("The picture could not be read"))
            #expect(board.string(forType: .string) == words, "what was copied before stays")
        }
    }
}
