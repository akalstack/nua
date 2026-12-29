import Testing

@testable import SelancarCore

/// When a page of AI comes into view by itself.
struct AIPageViewTests {
    @Test func `a page that is only read stays behind, and one that AI acts on comes in once`() {
        var view = AIPageView()
        view.begins(isAskedFor: false, goesOn: false)
        #expect(!view.comes(for: .looks, isOnTaskPage: false))
        #expect(view.comes(for: .acts, isOnTaskPage: false))
        view.didCome()
        #expect(!view.comes(for: .acts, isOnTaskPage: false), "the person went back to the chat")
        #expect(view.comes(for: .looks, isOnTaskPage: true), "whoever watches goes on with it")
        view.begins(isAskedFor: false, goesOn: true)
        #expect(!view.comes(for: .acts, isOnTaskPage: false), "an answer to a question is the same task")
        view.begins(isAskedFor: false, goesOn: false)
        #expect(view.comes(for: .acts, isOnTaskPage: false), "the next request is a new one")
    }

    @Test func `a page the person asked to see comes in as soon as it is there`() {
        var view = AIPageView()
        view.begins(isAskedFor: true, goesOn: false)
        #expect(view.comes(for: .looks, isOnTaskPage: false))
        view.begins(isAskedFor: false, goesOn: true)
        #expect(view.comes(for: .looks, isOnTaskPage: false), "an answer in between changes nothing about the wish")
        view.didCome()
        #expect(!view.comes(for: .looks, isOnTaskPage: false))
        view.begins(isAskedFor: true, goesOn: true)
        #expect(view.comes(for: .looks, isOnTaskPage: false), "asked for again")
    }

    @Test(arguments: [
        "open my GitHub issues", "Please open github.com", "Find the cheapest one and open it", "Can you go to Tokopedia?",
        "Show me the page", "show me example.com", "Buka pesanan saya", "Tolong tampilkan halamannya",
        "Cari hotel, lalu buka yang pertama",
    ])
    func `asks to see a page`(_ text: String) { #expect(PageWish.asksToSee(text)) }

    @Test(arguments: [
        "One waiting for my review", "Which pull requests are open?", "Open source editors for Mac", "Don't open anything",
        "Show me the cheapest flight", "Look at https://example.com/a", "Summarize the open issues", "Tampilkan harga termurah",
        "Is the shop open today?", "",
    ])
    func `does not ask to see a page`(_ text: String) { #expect(!PageWish.asksToSee(text)) }

    @Test(arguments: [
        "Go to the next page", "open the second result here", "Click the first link", "go back", "Buka hasil kedua di sini",
        "Ke halaman berikutnya", "Read this, then go to the next page",
    ])
    func `is about the page in front of the person`(_ text: String) { #expect(PageWish.isAboutThisPage(text)) }

    @Test(arguments: [
        "Look around", "Compare this page with others", "Open my GitHub issues", "What is on the next page?",
        "Is there a better offer than here?", "Bandingkan halaman ini dengan yang lain",
    ])
    func `may be looked up elsewhere`(_ text: String) { #expect(!PageWish.isAboutThisPage(text)) }

    @Test func `only a button of a cookie notice is one`() {
        #expect(CookieNotice.isAnswer("Accept all", in: "We use cookies to remember you."))
        #expect(CookieNotice.isAnswer("Tolak semua cookie", in: ""))
        #expect(!CookieNotice.isAnswer("Accept", in: "Ombak wants to join your team."))
        #expect(!CookieNotice.isAnswer("Delete cookies", in: "cookies"))
    }
}
