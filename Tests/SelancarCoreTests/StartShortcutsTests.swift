import Foundation
import Testing

@testable import SelancarCore

/// Which pictures stand below the input of a new tab, and in which order.
@Suite struct StartShortcutsTests {
    @Test func `there are four at most, each once, and never none`() {
        #expect(StartShortcuts(StartShortcut.places).all.count == StartShortcuts.most)
        #expect(StartShortcuts([.chat, .chat, .history]).all == [.chat, .history])
        #expect(StartShortcuts([]) == .usual)
        var one = StartShortcuts([.chat])
        one.remove(.chat)
        #expect(one.all == [.chat], "who takes the last one away hides the row, and it is there again later")
        var full = StartShortcuts.usual
        full.add(.chat)
        #expect(full == .usual)
    }

    @Test func `one goes to the place of another, past those that cannot be seen now`() {
        var all = StartShortcuts.usual
        all.move(.gallery, to: .skills)
        #expect(all.all == [.gallery, .skills, .routines, .tasks])
        all.move(.gallery, to: .tasks)
        #expect(all.all == [.skills, .routines, .tasks, .gallery])
        all.move(.chat, to: .tasks)
        #expect(all.all == [.skills, .routines, .tasks, .gallery], "it is not there")
    }

    @Test func `changing to one that is there swaps the two`() {
        var all = StartShortcuts.usual
        all.change(.skills, to: .gallery)
        #expect(all.all == [.gallery, .routines, .tasks, .skills])
        all.change(.routines, to: .downloads)
        #expect(all.all == [.gallery, .downloads, .tasks, .skills])
    }

    @Test func `a deleted skill leaves its place to a usual one`() {
        let chosen = StartShortcuts([.skill("a"), .skills, .macro("b"), .chat])
        #expect(chosen.filled { $0 != .skill("a") }.all == [.routines, .skills, .macro("b"), .chat])
        #expect(chosen.filled { !$0.isOwn }.all == [.routines, .skills, .tasks, .chat])
        #expect(chosen.filled { _ in true } == chosen)
    }

    @Test func `they come back from the file, and what is wrong there is left out`() throws {
        var look = Look.standard
        look.newTab.shortcuts = StartShortcuts([.macro("7"), .passwords, .skill("a:b"), .routine("r")])
        look.newTab.showsShortcuts = false
        #expect(try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look)) == look)
        for (file, wanted) in [
            (#"["history", 7, "moon", "skill:", "history", "chat"]"#, [StartShortcut.history, .chat]),
            (#"[]"#, StartShortcuts.usual.all), (#""history""#, StartShortcuts.usual.all),
        ] {
            let text = #"{"newTab":{"shortcuts":\#(file)}}"#
            #expect(try JSONDecoder().decode(Look.self, from: Data(text.utf8)).newTab.shortcuts.all == wanted, "\(file)")
        }
    }

    @Test func `a theme never changes them`() {
        var own = Look.standard
        own.newTab.shortcuts = StartShortcuts([.history, .chat])
        var made = Look.standard
        made.newTab.shortcuts = StartShortcuts([.passwords])
        let worn = own.wearing(BrowserTheme(name: "x", look: made))
        #expect(worn.newTab.shortcuts.all == [.history, .chat])
        #expect(BrowserTheme(name: "x", look: own).look.newTab.shortcuts == .usual, "and it is in no file for others")
    }
}
