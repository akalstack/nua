/// What the person removed as long as Undo can bring it back: out of sight, and not deleted yet. The names are saved, so
/// what was left like that when Selancar ended is deleted at the next start, and never comes back by itself.
struct Leaving {
    private let key: String
    private(set) var ids: Set<String> = []
    /// From the last time Selancar ran.
    private var left: Set<String>

    init(_ key: String) {
        self.key = key
        left = Preferences.load(key, Set<String>())
        ids = left
    }

    /// Once: what still has to be deleted.
    mutating func takeLeft() -> Set<String> {
        defer { left = [] }
        return left
    }

    mutating func insert(_ id: String) { set(ids.union([id])) }
    mutating func remove(_ id: String) { set(ids.subtracting([id])) }

    private mutating func set(_ new: Set<String>) {
        ids = new
        if new.isEmpty { Preferences.remove(key) } else { Preferences.save(new, key) }
    }
}
