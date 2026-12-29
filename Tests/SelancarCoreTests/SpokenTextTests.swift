import SelancarCore
import Testing

@Suite struct SpokenTextTests {
    @Test func `an article is read block by block, and what has no words is left out`() throws {
        var text = try #require(SpokenText(title: "The harbour", blocks: ["Two  tides\na day.", "* * *", "Boats leave."]))
        #expect(text.pieces.map(\.text) == ["The harbour", "Two tides a day.", "Boats leave."])
        #expect(text.pieces.map(\.block) == [nil, 0, 2], "the page marks the block it counted")
        #expect(text.goOn() && text.goOn() && !text.goOn())
        #expect(SpokenText(blocks: ["—", " "]) == nil)
    }

    @Test func `another pace goes on at the word, and back goes to the start of a piece first`() throws {
        var text = try #require(SpokenText(selected: "One.\nThe boats leave with the tide, early, before the fog comes."))
        _ = text.goOn()
        text.spoke(to: 10)
        #expect(text.rest.hasPrefix("leave with"))
        text.spoke(to: 50)
        text.goBack()
        #expect(text.index == 1 && text.offset == 0)
        text.goBack()
        #expect(text.index == 0)
    }

    @Test func `captions keep the newest words, and what was only guessed is replaced`() {
        var text = CaptionText(limit: 20)
        text.heard("Welcome to the har", isFinal: false)
        text.heard("Welcome to the harbour.", isFinal: true)
        #expect(text.words == "to the harbour.")
        text.heard(" The", isFinal: false)
        text.heard(" The tide", isFinal: false)
        #expect(text.words == "harbour. The tide")
    }

    @Test func `captions listen for the closest language this Mac knows`() {
        let known = ["de_AT", "de_DE", "en_GB", "en_US", "id_ID"]
        #expect(CaptionText.language(["en-GB"], among: known) == "en_GB")
        #expect(CaptionText.language(["xx", "de"], among: known) == "de_DE")
        #expect(CaptionText.language(["en-ID", "id-ID"], among: known) == "en_US", "the first language of the Mac counts")
        #expect(CaptionText.language(["in"], among: known) == "id_ID")
        #expect(CaptionText.language(["sv"], among: known) == nil)
    }
}
