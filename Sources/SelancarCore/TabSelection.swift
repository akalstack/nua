/// Several tabs chosen at once, as files are in Finder. The page in view does not change.
public struct TabSelection: Equatable, Sendable {
    private typealias Selection = ListSelection<TabOutline.RowID, TabID>
    private var list = ListSelection<TabOutline.RowID, TabID>()

    public init() {}

    public var ids: Set<TabID> { list.ids }
    /// Where the arrow keys are, while the tab list has the keyboard.
    public var cursor: TabOutline.RowID? { list.cursor }
    public var isEmpty: Bool { list.isEmpty }

    /// What an action on this tab is about: the whole selection when the tab is in it, else its own item.
    public func targets(for id: TabID, in outline: TabOutline) -> [TabID] {
        ids.contains(id) ? Array(ids) : outline.row(of: id).map(outline.tabs(of:)) ?? [id]
    }

    private static func rows(_ outline: TabOutline, _ active: TabID? = nil) -> Selection.Rows {
        Selection.Rows(outline.rowIDs, open: active.flatMap(outline.row(of:))) { row, isEnd in
            // The heading of an open group stands for its tabs only when it is an end of the range.
            if case .group(let id) = row, !isEnd, !outline.isFolded(id) { return [] }
            return outline.tabs(of: row)
        }
    }

    // MARK: Pointer

    /// Shift-click: everything from the tab in view, or from the last tab that was added, to this row.
    public mutating func extend(to row: TabOutline.RowID, in outline: TabOutline, active: TabID?) {
        list.extend(to: row, in: Self.rows(outline, active))
    }

    /// Command-click: adds a row or takes it away. The first one joins the tab in view.
    public mutating func toggle(_ row: TabOutline.RowID, in outline: TabOutline, active: TabID?) {
        list.toggle(row, in: Self.rows(outline, active))
    }

    public mutating func selectAll(in outline: TabOutline) { list.select(outline.tabs) }

    public mutating func clear() { list.clear() }

    // MARK: Keyboard

    public mutating func beginKeyboard(in outline: TabOutline, active: TabID?) {
        list.beginKeyboard(in: Self.rows(outline, active))
    }

    public mutating func endKeyboard() { list.endKeyboard() }

    public mutating func point(at row: TabOutline.RowID) { list.point(at: row) }

    /// The arrow keys. With Shift they take along what they pass.
    public mutating func moveCursor(by offset: Int, extending: Bool, in outline: TabOutline, active: TabID?) {
        list.moveCursor(by: offset, extending: extending, in: Self.rows(outline, active))
    }

    /// Tabs that are gone are not selected any more.
    public mutating func keep(_ existing: Set<TabID>, in outline: TabOutline) { list.keep(existing, in: Self.rows(outline)) }
}

extension TabOutline {
    public func isFolded(_ id: TabGroup.ID) -> Bool {
        rows.contains { if case .group(id, _, let isFolded, _) = $0 { isFolded } else { false } }
    }
}
