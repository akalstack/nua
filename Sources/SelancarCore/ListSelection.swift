/// Several rows chosen with the pointer or the keys, the same way in every list. A row can stand for several items, such as a
/// folded group for its tabs.
public struct ListSelection<Row: Hashable & Sendable, Item: Hashable & Sendable>: Equatable, Sendable {
    /// The rows as they are seen, from the top.
    public struct Rows {
        let all: [Row]
        /// - Parameter isEnd: The row is where a range begins or ends, and not only passed by it.
        let items: (_ row: Row, _ isEnd: Bool) -> [Item]
        /// The row that is open. A selection begins there.
        let open: Row?

        public init(_ all: [Row], open: Row?, items: @escaping (_ row: Row, _ isEnd: Bool) -> [Item]) {
            (self.all, self.open, self.items) = (all, open, items)
        }

        fileprivate func range(from a: Row, to b: Row) -> [Item] {
            guard let first = all.firstIndex(of: a), let last = all.firstIndex(of: b) else { return items(b, true) }
            return all[min(first, last)...max(first, last)].flatMap { items($0, $0 == a || $0 == b) }
        }
    }

    public private(set) var ids: Set<Item> = []
    /// Where a range begins.
    private var anchor: Row?
    /// Where the arrow keys are, while the list has the keyboard.
    public private(set) var cursor: Row?

    public init() {}

    public var isEmpty: Bool { ids.isEmpty }

    // MARK: Pointer

    /// Shift-click: everything from the open row, or from the last one that was added, to this one.
    public mutating func extend(to row: Row, in rows: Rows) {
        let start = anchor ?? rows.open ?? row
        anchor = start
        cursor = row
        ids = Set(rows.range(from: start, to: row))
    }

    /// Command-click: adds a row or takes it away. The first one joins the open one.
    public mutating func toggle(_ row: Row, in rows: Rows) {
        let items = Set(rows.items(row, true))
        guard !items.isEmpty else { return }
        if ids.isEmpty, let open = rows.open, open != row { ids = Set(rows.items(open, true)) }
        if items.isSubset(of: ids) { ids.subtract(items) } else { ids.formUnion(items) }
        anchor = row
        cursor = row
        // Only the open one is left: that is no selection.
        if let open = rows.open, ids == Set(rows.items(open, true)) { ids = [] }
    }

    public mutating func select(_ all: [Item]) { ids = Set(all) }

    public mutating func clear() {
        ids = []
        anchor = nil
    }

    // MARK: Keyboard

    public mutating func beginKeyboard(in rows: Rows) {
        if cursor.map(rows.all.contains) != true { cursor = rows.open ?? rows.all.first }
    }

    public mutating func endKeyboard() { cursor = nil }

    public mutating func point(at row: Row) { cursor = row }

    /// The arrow keys. With Shift they take along what they pass.
    public mutating func moveCursor(by offset: Int, extending: Bool, in rows: Rows) {
        beginKeyboard(in: rows)
        guard let cursor, let index = rows.all.firstIndex(of: cursor) else { return }
        let next = rows.all[min(max(index + offset, 0), rows.all.count - 1)]
        if extending {
            let start = ids.isEmpty ? cursor : anchor ?? cursor
            anchor = start
            ids = Set(rows.range(from: start, to: next))
        } else {
            clear()
        }
        self.cursor = next
    }

    /// What is gone is not selected any more.
    public mutating func keep(_ existing: Set<Item>, in rows: Rows) {
        ids.formIntersection(existing)
        if let cursor, !rows.all.contains(cursor) { self.cursor = nil }
        if let anchor, !rows.all.contains(anchor) { self.anchor = nil }
    }
}

extension ListSelection.Rows where Row == Item {
    /// A plain list, where a row is what it stands for.
    public init(_ all: [Row], open: Row?) {
        self.init(all, open: open.flatMap { all.contains($0) ? $0 : nil }) { row, _ in [row] }
    }
}
