import Foundation
import Testing

@testable import SelancarCore

/// The heading over the tabs in the sidebar: what stays when the list is folded, and what Clear may close.
struct TabHeadingTests {
    var list = TabList()

    private var titles: String { list.tabs.map(\.title).joined() }

    private mutating func open(_ titles: String) -> [TabID] { titles.map { list.open(url: nil, title: String($0)) } }

    private func outline() -> TabOutline { list.outline(hasHeading: true) }

    @Test mutating func `the heading stands above the open tabs and below the pinned ones`() {
        let ids = open("abc")
        list.setPinned(true, [ids[0]])
        #expect(outline().rowIDs == [.unit(ids[0]), .heading, .unit(ids[1]), .unit(ids[2]), .newTab])
        #expect(outline().rows.first == .heading(isFolded: false, count: 2))
        #expect(!list.outline().rowIDs.contains(.heading), "tabs on top have none")
    }

    @Test mutating func `looking up all tabs at once finds what looking up each of them finds`() {
        let ids = open("abcdefg")
        list.setPinned(true, [ids[0]])
        list.group([ids[1], ids[2]], name: "Trip")
        list.openSideBySide([ids[3], ids[4]])
        list.setFolded(true, list.groups[0].id)
        let all = outline(), found = all.unitsByTab
        for id in ids { #expect(found[id].map { .unit($0.id) } == all.row(of: id)) }
        #expect(found[ids[1]] == nil && found[ids[4]]?.tabs == [ids[3], ids[4]])
        #expect(Set(list.splitPanes.keys) == Set(ids.filter { list.split(of: $0) != nil }))
    }

    @Test mutating func `a folded list shows only the tab in view, without its group`() {
        let ids = open("abcd")
        list.group([ids[1], ids[2]], name: "Trip")
        list.select(ids[2])
        list.isListFolded = true
        #expect(outline().rowIDs == [.heading, .unit(ids[2])])
        #expect(outline().units.map(\.group) == [nil])
        list.select(ids[0])
        #expect(outline().rowIDs == [.heading, .unit(ids[0])], "another tab in view takes its place")
    }

    @Test mutating func `pages side by side stay together in a folded list`() throws {
        let ids = open("abc")
        list.openSideBySide([ids[0], ids[1]])
        list.select(ids[1])
        list.isListFolded = true
        #expect(outline().units.map { Set($0.tabs) } == [[ids[0], ids[1]]])
    }

    @Test mutating func `with a pinned tab in view only the heading is left`() {
        let ids = open("ab")
        list.setPinned(true, [ids[0]])
        list.select(ids[0])
        list.isListFolded = true
        #expect(outline().rowIDs == [.unit(ids[0]), .heading])
    }

    @Test mutating func `tabs on top show everything, also when the list was folded in the sidebar`() {
        let ids = open("abc")
        list.isListFolded = true
        #expect(list.outline().rowIDs == ids.map { .unit($0) } + [.newTab])
        list.selectNeighbor(offset: 1)
        #expect(list.activeID == ids[0], "and the keys go through all tabs")
    }

    @Test mutating func `whether the list is folded comes back after a restart`() throws {
        _ = open("ab")
        list.isListFolded = true
        #expect(try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(list)).isListFolded)
        list.isListFolded = false
        let saved = try JSONEncoder().encode(list)
        #expect(!String(decoding: saved, as: UTF8.self).contains("isListFolded"), "older windows do not say anything about it")
        #expect(try JSONDecoder().decode(TabList.self, from: saved).isListFolded == false)
    }

    @Test mutating func `the first tab begins right below the heading`() throws {
        let ids = open("ab")
        let arrangement = VerticalTabArrangement(width: 200, size: .comfortable)
        let frames = arrangement.frames(outline())
        let heading = try #require(frames.rows[.heading]), first = try #require(frames.tabs[ids[0]])
        #expect(heading.height == VerticalTabArrangement.headingHeight && heading.width == 200)
        #expect(first.minY == heading.maxY)
        list.isListFolded = true
        let folded = arrangement.frames(outline())
        #expect(folded.tabs[ids[1]]?.minY == first.minY, "the tab in view comes up to it")
        #expect(folded.size.height == first.maxY)
    }

    @Test(arguments: TabSize.allCases) mutating func `at rest there is only a usual space between the pinned tabs and the others`(
        _ size: TabSize
    ) throws {
        let ids = open("abcd"), arrangement = VerticalTabArrangement(width: 200, size: size)
        list.setPinned(true, [ids[0]])
        func space() throws -> CGFloat {
            let frames = arrangement.frames(outline()), tile = try #require(frames.tabs[ids[0]])
            let heading = try #require(frames.rows[.heading])
            #expect(heading.minY >= tile.maxY, "the word has room of its own, so nothing moves when it comes up")
            let rows = outline().rows.map(\.id).filter { $0 != .heading }.compactMap { frames.rows[$0]?.minY }
            return try #require(rows.min()) - tile.maxY
        }
        #expect(try space() == 18, "less than half a row")
        list.group([ids[1], ids[2]], name: "Trip")
        #expect(try space() == 18, "also with a group first")
        list.isListFolded = true
        #expect(try space() == 18, "and with the list folded")
    }

    // MARK: Clear

    @Test mutating func `Clear leaves pinned tabs, the tab in view, tabs in use and Earlier`() {
        let ids = open("abcdef")
        list.setPinned(true, [ids[0]])
        list.group([ids[1], ids[2]], name: "Trip")
        list.select(ids[5])
        #expect(list.clearable() == [ids[1], ids[2], ids[3], ids[4]])
        #expect(list.clearable(keeping: [ids[2], ids[3]]) == [ids[1], ids[4]])
        list.sweep(olderThan: 60, now: .now + 3600, keeping: [ids[1], ids[2], ids[3]])
        #expect(list.clearable() == [ids[1], ids[2], ids[3]], "what is in Earlier is put away already")
    }

    @Test mutating func `with one page in use, all pages beside it stay`() {
        let ids = open("abcd")
        list.openSideBySide([ids[0], ids[1]])
        list.select(ids[3])
        #expect(list.clearable(keeping: [ids[1]]) == [ids[2]])
        list.select(ids[0])
        #expect(list.clearable() == [ids[2], ids[3]])
    }

    @Test mutating func `closed tabs come back in the same order and groups, and the tab in view stays`() {
        let ids = open("abcdefg")
        list.group([ids[1], ids[2]], name: "Trip")
        list.group([ids[4], ids[5]], name: "Work")
        list.openSideBySide([ids[0], ids[6]])
        list.select(ids[3])
        let before = list
        let gone = list.clearable()
        list.close(gone)
        #expect(list.tabs.map(\.id) == [ids[3]] && list.groups.isEmpty)
        _ = list.reopen(Set(gone))
        #expect(list.tabs.map(\.id) == before.tabs.map(\.id))
        #expect(list.outline() == before.outline())
        #expect(list.groups == before.groups && list.activeID == ids[3])
    }
}
