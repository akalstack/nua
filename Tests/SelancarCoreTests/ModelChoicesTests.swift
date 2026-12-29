import Foundation
import Testing

@testable import SelancarCore

@Suite struct ModelChoicesTests {
    private let all = ["opus", "sonnet", "haiku"]

    @Test func `nothing is different until the person changes something`() {
        let choices = ModelChoices()
        #expect(choices.arranged(all) == all && !all.contains(where: choices.isHidden) && choices.isUsual)
    }

    @Test func `a new model is listed at its usual place, also after a change`() {
        var choices = ModelChoices()
        choices.setHidden(true, "haiku", of: all)
        choices.move("haiku", by: -2, among: all, of: all)
        #expect(choices.arranged(all) == ["haiku", "opus", "sonnet"])
        let more = ["opus", "opus next", "sonnet", "haiku"]
        #expect(choices.arranged(more) == ["haiku", "opus", "opus next", "sonnet"])
        #expect(choices.isHidden("haiku") && !choices.isHidden("opus next"))
        #expect(choices.arranged(["brand new"] + all).first == "brand new", "its AI has it first, so it is first here")
    }

    @Test func `new models stay hidden once all were hidden, until all are shown again`() {
        var choices = ModelChoices()
        choices.hideAll(except: "opus")
        #expect(!choices.isHidden("opus") && choices.isHidden("sonnet") && choices.isHidden("new"))
        choices.setHidden(false, "sonnet", of: all)
        #expect(!choices.isHidden("sonnet") && choices.isHidden("new"))
        choices.showAll()
        #expect(!choices.isHidden("new") && choices.isUsual)
        for id in all { choices.setHidden(true, id, of: all) }
        #expect(choices.hidesNew && choices.isHidden("new"), "one by one is the same as all at once")
    }

    @Test func `what an AI does not name for the moment is not lost`() {
        var choices = ModelChoices()
        choices.move("haiku", by: -1, among: all, of: all)
        choices.setHidden(true, "sonnet", of: all)
        #expect(choices.arranged([]).isEmpty)
        // Moved while one of them is missing.
        choices.move("haiku", by: -1, among: ["opus", "haiku"], of: ["opus", "haiku"])
        #expect(choices.arranged(all) == ["haiku", "sonnet", "opus"], "sonnet stood behind haiku, and still does")
        #expect(choices.isHidden("sonnet"))
    }

    @Test func `a move stops at the ends`() {
        var choices = ModelChoices()
        choices.move("opus", by: -1, among: all, of: all)
        choices.move("haiku", by: 5, among: all, of: all)
        #expect(choices.isUsual)
        choices.move("opus", by: 9, among: all, of: all)
        #expect(choices.arranged(all) == ["sonnet", "haiku", "opus"])
    }

    @Test func `one that was added comes into view and leaves nothing behind`() {
        var choices = ModelChoices()
        choices.hideAll()
        choices.add(.init(id: "secret"))
        choices.setName("  Mine ", of: "secret")
        #expect(!choices.isHidden("secret") && choices.name(of: "secret") == "Mine")
        choices.showAll()
        choices.remove("secret")
        #expect(choices.isUsual)
    }

    @Test func `it is read again as it was saved`() throws {
        var choices = ModelChoices()
        choices.hideAll(except: "opus")
        choices.add(.init(id: "secret", canAct: false, readsPictures: true))
        choices.setName("Mine", of: "opus")
        choices.move("opus", by: 1, among: all, of: all)
        let lists: ModelLists = ["claude": choices]
        #expect(try JSONDecoder().decode(ModelLists.self, from: JSONEncoder().encode(lists)) == lists)
    }
}
