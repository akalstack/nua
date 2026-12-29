extension Array {
    /// Undo: what was taken out goes back beside its old neighbors. What came or moved meanwhile stays as it is.
    /// - Parameter old: The list as it was.
    public mutating func putBack<ID: Hashable>(
        from old: [Element], _ id: KeyPath<Element, ID>, only isMeant: (Element) -> Bool = { _ in true }
    ) {
        var places = Set(map { $0[keyPath: id] })
        var before: ID?
        for one in old {
            let name = one[keyPath: id]
            if !places.contains(name) {
                guard isMeant(one) else { continue }
                let place = before.flatMap { before in firstIndex { $0[keyPath: id] == before } }.map { $0 + 1 } ?? 0
                insert(one, at: place)
                places.insert(name)
            }
            before = name
        }
    }
}
