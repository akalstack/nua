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
        let live = ImageAnalyzer.isSupported ? await withLimit(.seconds(12), { await readLive(picture) }) : nil
        if let live, !live.isEmpty { return live }
        if let simple = await readSimply(picture), !simple.isEmpty { return simple }
        return live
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

    func copyText(from picture: () async -> CGImage?, to board: NSPasteboard = .general) async {
        guard let picture = await picture() else {
            return notify(Notice(text: say("The picture could not be read"), kind: "pictureText"))
        }
        guard let text = await PictureText.read(picture) else {
            return notify(Notice(text: say("The picture could not be read"), kind: "pictureText"))
        }
        guard !text.isEmpty else { return notify(Notice(text: say("No text was found in this picture"), kind: "pictureText")) }
        board.clearContents()
        board.setString(text, forType: .string)
        notify(Notice(text: say("Text copied"), kind: "pictureText"))
    }
}
