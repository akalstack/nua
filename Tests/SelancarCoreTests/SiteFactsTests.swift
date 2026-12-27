import Foundation
import SelancarCore
import Testing

@Suite struct SiteFactsTests {
    @Test(arguments: [
        ("https://waves.example/", SiteConnection.encrypted), ("http://waves.example/", .open),
        ("http://127.0.0.1:80/", .thisMac),
        ("HTTP://LOCALHOST/", .thisMac), ("file:///tmp/a.html", .file), ("chrome-extension://abc/page.html", .ofExtension),
        ("about:blank", .none),
    ])
    func `the connection is told by how the page came here`(address: String, connection: SiteConnection) {
        #expect(SiteConnection(URL(string: address)) == connection)
        #expect(connection.isWarning == (connection == .open))
        #expect(SiteConnection(URL(string: address), hasFailed: true) == .failed, "nothing is claimed about a page that failed")
    }

    @Test func `what a site keeps is said in a few words`() {
        #expect(KeptData(cookies: 0).text == "Nothing kept" && KeptData(cookies: 0, bytes: 0).isEmpty)
        #expect(KeptData(cookies: 1).text == "1 cookie")
        #expect(KeptData(cookies: 12, bytes: 3_400_000).text.hasPrefix("12 cookies, 3"))
        #expect(!KeptData(cookies: 0, bytes: 5000).text.contains("cookie"))
    }

    @Test(arguments: [760.0, 1280, 2560], TabLayout.allCases)
    func `the panel of a site opens below its icon and stays in the window`(width: Double, tabs: TabLayout) {
        for height in [420.0, 900] {
            let layout = ShellLayout(
                window: CGSize(width: width, height: height), tabs: tabs, isSidebarOpen: true, isAssistantOpen: false)
            let panel = layout.sitePanel(size: CGSize(width: 320, height: 500))
            #expect(CGRect(origin: .zero, size: layout.window).contains(panel))
            #expect(panel.minX == layout.addressBar.minX && panel.minY > layout.addressBar.maxY)
        }
    }

    // MARK: What a site asks for

    @Test(arguments: [640.0, 760, 1280, 2560], TabLayout.allCases)
    func `a question opens at the edge of the panel, whatever is around the page`(width: Double, tabs: TabLayout) {
        for (isOpen, side) in [(true, SidebarSide.left), (true, .right), (false, .left)] {
            for (hasChat, isFull) in [(false, false), (true, false), (false, true)] {
                let layout = ShellLayout(
                    window: CGSize(width: width, height: 700), tabs: tabs, isSidebarOpen: isOpen, side: side,
                    isAssistantOpen: hasChat, isFullScreen: isFull)
                let size = CGSize(width: 360, height: 130), card = layout.siteCard(for: nil, size: size)
                let panel = layout.sitePanel(size: size), about = "\(width) \(tabs) \(side) \(isOpen) \(hasChat) \(isFull)"
                #expect(card.minY == panel.minY && card.minY > layout.addressBar.maxY, "\(about)")
                #expect(card.minX <= panel.minX && card.minX >= layout.page.minX, "\(about)")
                #expect(card.maxX <= layout.page.maxX && card.width >= min(300, layout.page.width - 16), "\(about)")
                if layout.page.maxX - panel.minX > 380 { #expect(card.minX == panel.minX, "\(about)") }
            }
        }
    }
}
