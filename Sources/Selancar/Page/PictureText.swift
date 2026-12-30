import AppKit
import SelancarCore
import Vision
import VisionKit

/// The words in a picture, read by macOS on this Mac.
enum PictureText {
    /// Live Text is the best macOS has, but it needs files that macOS prepares and also throws away, always again when the
    /// disk is nearly full. Without them it waits for ever or says that there are no words. So it gets a limit, and when it
    /// finds nothing, the simple recognition looks too: it needs no such files, but knows only a few languages.
    /// - Returns: Nil when macOS could not look at it.
    static func read(_ picture: CGImage) async -> String? {
        await words(
            live: { ImageAnalyzer.isSupported ? await withLimit(.seconds(5), { await readLive(picture) }) : nil },
            simple: { await readSimply(picture) })
    }

    /// Nothing found by the simple one alone is no answer, because it may only not know the language.
    static func words(live: () async -> String?, simple: () async -> String?) async -> String? {
        let first = await live()
        if let first, !first.isEmpty { return first }
        if let second = await simple(), !second.isEmpty { return second }
        return first
    }

    private static func readLive(_ picture: CGImage) async -> String? {
        let found = try? await ImageAnalyzer().analyze(picture, orientation: .up, configuration: .init([.text]))
        return found?.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Does not wait for work that ignores its end.
    static func withLimit(_ limit: Duration, _ work: @escaping () async -> String?) async -> String? {
        let (answers, answer) = AsyncStream<String?>.makeStream()
        let working = Task { answer.yield(await work()) }
        let waiting = Task {
            try? await Task.sleep(for: limit)
            answer.yield(nil)
        }
        defer {
            working.cancel()
            waiting.cancel()
        }
        for await first in answers { return first }
        return nil
    }

    @concurrent static func readSimply(_ picture: CGImage) async -> String? {
        let look = VNRecognizeTextRequest()
        look.recognitionLevel = .fast
        guard (try? VNImageRequestHandler(cgImage: picture).perform([look])) != nil else { return nil }
        return (look.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

extension ShellModel {
    /// For the menu of a right click on a picture.
    func pictureMenu(_ picture: @escaping () async -> CGImage?) -> [NSMenuItem] {
        [.doing(say("Copy Text from Picture")) { [weak self] in Task { await self?.copyText(from: picture) } }]
    }

    func copyText(
        from picture: () async -> CGImage?, to board: NSPasteboard = .general,
        reading: (CGImage) async -> String? = PictureText.read
    ) async {
        guard let picture = await picture() else {
            return notify(Notice(text: say("The picture could not be read"), kind: "pictureText"))
        }
        guard let text = await reading(picture) else {
            return notify(Notice(text: say("The picture could not be read"), kind: "pictureText"))
        }
        guard !text.isEmpty else { return notify(Notice(text: say("No text was found in this picture"), kind: "pictureText")) }
        board.clearContents()
        board.setString(text, forType: .string)
        notify(Notice(text: say("Text copied"), kind: "pictureText"))
    }
}
