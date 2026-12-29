import AppKit
import SelancarCore
import Vision
import VisionKit

/// The words in a picture, read by macOS on this Mac.
enum PictureText {
    /// Live Text is a part of macOS that is ready at once. The other way prepares for half a minute the first time.
    static func read(_ picture: CGImage) async -> String {
        if ImageAnalyzer.isSupported {
            let look = ImageAnalyzer.Configuration([.text])
            if let found = try? await ImageAnalyzer().analyze(picture, orientation: .up, configuration: look) {
                return found.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return await readSlowly(picture)
    }

    @concurrent private static func readSlowly(_ picture: CGImage) async -> String {
        let look = VNRecognizeTextRequest()
        look.recognitionLevel = .accurate
        look.usesLanguageCorrection = true
        look.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(cgImage: picture).perform([look])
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
        let text = await PictureText.read(picture)
        guard !text.isEmpty else { return notify(Notice(text: say("No text was found in this picture"), kind: "pictureText")) }
        board.clearContents()
        board.setString(text, forType: .string)
        notify(Notice(text: say("Text copied"), kind: "pictureText"))
    }
}
