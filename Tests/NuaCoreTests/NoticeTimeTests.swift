import SelancarCore
import Testing

/// How long a line at the bottom of the page stays, with a clock that is only a number.
@Suite struct NoticeTimeTests {
    private func time(_ length: NoticeTime.Length = .usual, _ text: String = "Copied", action: Bool = false, voice: Bool = false)
        -> NoticeTime
    {
        NoticeTime(length, text: text, hasAction: action, staysForVoice: voice, at: 100)
    }

    @Test func `every line has one of a few lengths`() {
        #expect(time().end == 103)
        #expect(time(.usual, String(repeating: "word ", count: 40)).end == 105)
        #expect(time(action: true).end == 106)
        #expect(time(.important).end == 110 && time(.important, action: true).end == 110)
        #expect(time(.untilOver, action: true).end == nil)
    }

    @Test func `with VoiceOver a button waits for the person`() {
        #expect(time(action: true, voice: true).end == nil && time(.important, action: true, voice: true).end == nil)
        #expect(time(voice: true).end == 103)
    }

    @Test func `it stands still under the pointer, and leaves two seconds at least`() {
        var notice = time(action: true)
        notice.hold(at: 102)
        #expect(notice.end == nil)
        notice.goOn(at: 150)
        #expect(notice.end == 154)
        notice.hold(at: 153.5)
        notice.goOn(at: 160)
        #expect(notice.end == 162)
    }

    @Test func `the same thing again does not begin the time again`() {
        var notice = time(action: true)
        for second in 101...105 {
            notice = notice.followed(
                by: NoticeTime(.usual, text: "Copied", hasAction: true, at: Double(second)), words: "Copied", areNew: false,
                at: Double(second))
        }
        #expect(notice.end == 106)
        notice = notice.followed(
            by: NoticeTime(.usual, text: "Copied two", hasAction: true, at: 105.5), words: "Copied two", areNew: true, at: 105.5)
        #expect(notice.end == 108.5, "new words can still be read")
    }

    @Test func `what went on and is over now goes by itself`() {
        let running = time(.untilOver, action: true)
        let done = running.followed(
            by: NoticeTime(.usual, text: "Done", hasAction: false, at: 500), words: "Done", areNew: true, at: 500)
        #expect(done.end == 503)
        var held = running
        held.hold(at: 400)
        var after = held.followed(
            by: NoticeTime(.usual, text: "Done", hasAction: false, at: 500), words: "Done", areNew: true, at: 500)
        #expect(after.end == nil, "the pointer is still on it")
        after.goOn(at: 501)
        #expect(after.end == 504)
    }
}
