import Foundation
import SelancarCore
import SelancarEngine

/// The search engine of a profile. A private window uses the one of its profile.
@Observable
final class SearchSettings {
    private(set) var choice: SearchChoice
    @ObservationIgnored private let file: SavedFile<SearchChoice>

    /// - Parameter beginning: For a profile that has no choice of its own yet.
    init(file url: URL? = nil, beginning: SearchChoice = SearchChoice()) {
        file = SavedFile(url)
        // Read at once: it is small, and the first search can come right away.
        if let url, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(SearchChoice.self, from: data) {
            choice = saved
            if saved.engine == nil, let engine = beginning.engine { change { $0.choose(engine.id) } }
        } else {
            choice = beginning
            if beginning.engine != nil { file.save(beginning) }
        }
    }

    var isChosen: Bool { choice.engine != nil }
    /// Setup does not end without a choice. The other one is only for tests and measurements, which have no setup.
    var engine: SearchEngine { choice.engine ?? Self.usual }
    /// Searches go there until there is a choice.
    static let usual = SearchEngine.duckDuckGo

    func change(_ body: (inout SearchChoice) -> Void) {
        var new = choice
        body(&new)
        guard new != choice else { return }
        choice = new
        file.save(new)
    }

    func choose(_ engine: SearchEngine) { change { $0.choose(engine.id) } }

    /// The switch for suggestions stands right below, so what it says there counts from now on.
    func chooseInSetup(_ engine: SearchEngine) {
        change {
            $0.choose(engine.id)
            if $0.suggests == nil { $0.suggest(true) }
        }
    }

    func flush() async { await file.flush() }

    // MARK: Setup

    /// In a new order for each person, which then stays.
    static var order: [SearchEngine] {
        let saved = Preferences.store.stringArray(forKey: "searchOrder") ?? []
        let known = saved.compactMap { id in SearchEngine.ready.first { $0.id == id } }
        guard Set(known).count != SearchEngine.ready.count || known.count != saved.count else { return known }
        let new = SearchEngine.ready.shuffled()
        Preferences.store.set(new.map(\.id), forKey: "searchOrder")
        return new
    }
}

/// Where the person sent words that Selancar would have sent elsewhere, kept with the profile.
@Observable
final class ReturnMemory {
    private(set) var habits: ReturnHabits
    @ObservationIgnored private let file: SavedFile<ReturnHabits>
    @ObservationIgnored private let learns: Bool

    init(file url: URL? = nil, learns: Bool = true) {
        file = SavedFile(url)
        self.learns = learns
        habits =
            url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(ReturnHabits.self, from: $0) }
            ?? ReturnHabits()
    }

    func remember(_ text: String, _ kind: Destination.Kind) { if learns { change { $0.remember(text, kind) } } }
    /// - Returns: How it was, for Undo.
    func forget(_ gone: DeletedVisits, _ engines: [SearchEngine]) -> ReturnHabits {
        let old = habits
        switch gone {
        case .since(let start): forget(since: start)
        case .pages(let pages), .site(_, let pages):
            let texts = pages.flatMap { page in engines.compactMap { $0.words(in: page) } }
            if !texts.isEmpty { change { $0.forget(texts) } }
        }
        return old
    }
    func putBack(_ old: ReturnHabits) { change { $0 = old } }
    func forget(since start: Date?) { change { $0.forget(since: start) } }
    func flush() async { await file.flush() }

    private func change(_ body: (inout ReturnHabits) -> Void) {
        var new = habits
        body(&new)
        guard new != habits else { return }
        habits = new
        file.save(new)
    }
}

extension ShellModel {
    /// From the command bar. It can be taken back.
    func useSearchEngine(_ id: SearchEngine.ID) {
        let search = space.search, before = search.engine
        search.change { $0.choose(id) }
        guard search.engine != before else { return }
        notify(Notice(text: say("You now search with \(search.engine.name)"), action: (say("Undo"), { search.choose(before) })))
    }
}
