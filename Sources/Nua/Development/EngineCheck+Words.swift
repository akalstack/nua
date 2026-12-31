import AppKit
import PDFKit
import SelancarCore
import SelancarEngine

/// What a page says in its sound and its pictures, and the page as a file: live captions, Copy Text from Picture, PDF.
extension EngineCheck {
    func wordsOfPages() async {
        await show("media/talk")
        _ = await wait(8) { self.page.title == "Harbour talk" && !self.page.isLoading }
        await pause(0.5)
        let board = NSPasteboard.general, before = board.string(forType: .string)
        defer {
            board.clearContents()
            if let before { board.setString(before, forType: .string) }
        }
        // Chromium has more of Google in its menu while VoiceOver runs.
        AccessibilityTree.listen()
        let titles = await titlesOfPageMenu(pressing: "Copy Text from Picture")
        let isCopied = await wait(10) { self.shell.notice?.kind == "pictureText" }
        let words = board.string(forType: .string) ?? ""
        check(
            "the words of a picture are copied", isCopied && words.contains("Boats leave") && words.contains("at seven"),
            "\(shell.notice?.text ?? "") \(words) \(titles)")
        check("what belongs to Google is not in the menu", !titles.contains { $0.contains("Google") }, "\(titles)")

        let paper = await page.engine.pdf().flatMap(PDFDocument.init(data:))
        check("a page can be a PDF", paper?.string?.contains("The harbour") == true, "\(paper?.pageCount ?? 0) pages")

        guard let captioner = LiveCaptions.ofThisMac(), (try? await captioner.needsDownload("en_US")) == false else {
            return check("captions: this Mac has no English for them, so they were not tried", true)
        }
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        check("the page plays", await wait(8) { self.page.isPlaying })
        shell.toggleLiveCaptions()
        let captions = shell.liveCaptions
        var heard = ""
        let isWritten = await wait(25) {
            heard = captions.text.words
            return heard.lowercased().contains("tide comes in")
        }
        check("what a page says is written down", isWritten, "\(captions.state) \(captions.language) \(heard)")
        check("and stands over the page", shell.showsCaptions)
        await show("page/1")
        await pause(0.3)
        check("the same site goes on", captions.isOn)
        shell.toggleLiveCaptions()
        check("they end when the person says so", !captions.isOn)
    }
}
