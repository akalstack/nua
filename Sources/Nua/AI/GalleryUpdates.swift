import Foundation
import SelancarAI
import SelancarCore

/// Something of the Gallery that is here and has a newer version, with what would change.
struct GalleryUpdate: Identifiable {
    enum What {
        case skill(SkillUpdate, old: Skill, new: SkillText)
        /// Parts the package did not have when the person set it up.
        case package(Package, [PackagePart])
        case theme(BrowserTheme, GalleryItem)
    }

    let id: String
    let title: String
    let what: What
    /// What it did not ask for before, in whole sentences.
    let asks: [String]
    var isEdited = false

    /// It never goes along with the others.
    var needsOwnYes: Bool { !asks.isEmpty || isEdited }
}

/// The one look at all updates before they are made.
@Observable
final class UpdateAll: Identifiable {
    struct Row: Identifiable {
        var update: GalleryUpdate
        var isWanted: Bool
        var problem: String?
        var id: String { update.id }
    }

    private(set) var rows: [Row]
    private(set) var isWorking = false
    private(set) var done = 0

    /// Those that need their own yes come first, and are not chosen.
    init(_ updates: [GalleryUpdate]) {
        rows = (updates.filter(\.needsOwnYes) + updates.filter { !$0.needsOwnYes })
            .map { Row(update: $0, isWanted: !$0.needsOwnYes) }
    }

    var wanted: Int { rows.count(where: \.isWanted) }

    func want(_ id: String, _ isWanted: Bool) {
        if let at = rows.firstIndex(where: { $0.id == id }) { rows[at].isWanted = isWanted }
    }

    /// One after the other. What fails stays with its reason, and the others are made.
    func run(only id: String? = nil, in shell: ShellModel) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        for row in rows where id == nil ? row.isWanted : row.id == id {
            let problem = await shell.make(row.update)
            guard let at = rows.firstIndex(where: { $0.id == row.id }) else { continue }
            guard let problem else {
                rows.remove(at: at)
                done += 1
                continue
            }
            // The Gallery may have an even newer one by now. It shows what that changes, and waits for a new yes.
            rows[at].problem = problem
            if let now = shell.galleryUpdates.first(where: { $0.id == row.id }), !now.isSame(as: row.update) {
                rows[at].update = now
                rows[at].isWanted = false
            }
        }
    }
}

extension GalleryUpdate {
    fileprivate func isSame(as other: GalleryUpdate) -> Bool {
        switch (what, other.what) {
        case (.skill(let a, _, _), .skill(let b, _, _)): a == b
        case (.package(_, let a), .package(_, let b)): a == b
        case (.theme(_, let a), .theme(_, let b)): a == b
        default: false
        }
    }
}

extension ShellModel {
    /// Of every kind that can have one: skills with other words, packages with new parts, and themes that came from the list.
    /// An app is looked up at its own address, and macros become the person's own, so none of these waits for an update.
    var galleryUpdates: [GalleryUpdate] {
        guard let skills, ai.isOn(.chat) else { return themeUpdates }
        let changed = skills.updates.compactMap { update -> GalleryUpdate? in
            guard let old = skills[update.skill], let item = skills.gallery.first(where: { $0.id == update.item }),
                case .skill(let new) = item.what
            else { return nil }
            return GalleryUpdate(
                id: update.item, title: item.title, what: .skill(update, old: old, new: new), asks: skills.asks(update),
                isEdited: update.isEdited)
        }
        return (changed + packageUpdates + themeUpdates).sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    var packageUpdates: [GalleryUpdate] {
        let ids = space.packages.shelf.ids
        return allPackages.filter { ids.contains($0.id) }.compactMap { package in
            guard case .update(let new) = state(of: package) else { return nil }
            return GalleryUpdate(
                id: "package " + package.id, title: package.title, what: .package(package, new),
                asks: new.map { part in
                    switch part {
                    case .skill(let id): say("Adds the skill \(titleInGallery(id))")
                    case .connector(let id): say("Wants to connect \(titleInGallery(id))")
                    }
                })
        }
    }

    private func titleInGallery(_ id: String) -> String { skills?.gallery.first { $0.id == id }?.title ?? id }

    /// Nil when it worked, or why it did not.
    fileprivate func make(_ update: GalleryUpdate) async -> String? {
        if case .theme(let old, let item) = update.what { return await load(online: item, inPlaceOf: old) }
        guard let skills else { return say("AI is turned off.") }
        switch update.what {
        case .skill(let skill, _, _): return await skills.make(skill)
        case .theme: return nil
        case .package(let package, let new):
            let kept = space.packages.shelf
            let had = parts(of: package).filter { kept.isWanted($0, in: package.id) == true }
            await setUp(package, wanted: Set(had).union(new))
            let isMissing = new.contains { if case .skill = $0 { ready([$0]).isEmpty } else { false } }
            return isMissing ? skills.problem ?? say("A skill could not be added") : nil
        }
    }
}

extension Skills {
    /// What a newer version would use that this one does not.
    func asks(_ update: SkillUpdate) -> [String] {
        var all: [String] = []
        if update.leavesSites { all.append(say("Works on every site now")) }
        if !update.newSites.isEmpty { all.append(say("Uses more sites: \(say(all: update.newSites))")) }
        if !update.newServices.isEmpty {
            let names = update.newServices.map { id in
                gallery.first { $0.id == id }?.title ?? book[role: id]?.title ?? id
            }
            all.append(say("Uses more apps: \(say(all: names))"))
        }
        return all
    }
}
