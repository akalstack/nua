import AppKit
import SelancarCore
import Vision
import VisionKit

/// The words in a picture, read by macOS on this Mac.
enum PictureText {
    /// Live Text is a part of macOS that is ready at once. It runs on the part of the Mac made for such work, and when that is
    /// in trouble it can wait for ever. So it gets a limit, and the other way takes the usual processor.
    /// - Returns: Nil when macOS could not look at it.
    static func read(_ picture: CGImage) async -> String? {
        // After macOS cleaned up what it had prepared for this, the first ones to ask get an error while it does that again.
        for _ in 0..<2 {
            if ImageAnalyzer.isSupported, let text = await withLimit(.seconds(12), { await readLive(picture) }) { return text }
            if let text = await readSlowly(picture) { return text }
        }
        return nil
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

    @concurrent private static func readSlowly(_ picture: CGImage) async -> String? {
        let look = VNRecognizeTextRequest()
        look.recognitionLevel = .accurate
        look.usesLanguageCorrection = true
        look.automaticallyDetectsLanguage = true
        for (stage, devices) in (try? look.supportedComputeStageDevices) ?? [:] {
            look.setComputeDevice(devices.first { if case .cpu = $0 { true } else { false } }, for: stage)
        }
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
