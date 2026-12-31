import SelancarAI
import SelancarCore
import SwiftUI

/// Every update and what it changes, and then one button for all that need no yes of their own.
struct GalleryUpdateAll: View {
    let shell: ShellModel
    let all: UpdateAll
    let close: () -> Void
    /// Those whose changes were folded away.
    @State private var folded: Set<String> = []

    private var own: [UpdateAll.Row] { all.rows.filter(\.update.needsOwnYes) }
    private var rest: [UpdateAll.Row] { all.rows.filter { !$0.update.needsOwnYes } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(say(all.rows.count, "1 update", "\(all.rows.count) updates")).words(17, .semibold)
                .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            FadingScroll(upTo: 420) {
                VStack(alignment: .leading, spacing: 18) {
                    if !own.isEmpty {
                        part(
                            say("Look at these first"),
                            say("They want more than before, or you changed them. Choose which to update."), own)
                    }
                    if !rest.isEmpty { part(own.isEmpty ? nil : say("The others"), nil, rest) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(say("Later"), action: close).keyboardShortcut(.cancelAction)
                Button(all.isWorking ? say("Updating…") : say(all.wanted, "Update 1", "Update \(all.wanted)")) { run() }
                    .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(all.isWorking || all.wanted == 0)
            }
        }
        .padding(20).frame(width: 600).background(Theme.surface).buttonStyle(.quiet)
    }

    private func run(only id: String? = nil) {
        Task {
            await all.run(only: id, in: shell)
            guard all.rows.isEmpty else { return }
            close()
            shell.notify(Notice(text: say(all.done, "1 updated", "\(all.done) updated")))
        }
    }

    private func part(_ title: String?, _ note: String?, _ rows: [UpdateAll.Row]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
            if let note { Text(note).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
            VStack(spacing: 0) { ForEach(rows, content: row) }.padding(4).card()
        }
    }

    private func row(_ row: UpdateAll.Row) -> some View {
        let isOpen = !folded.contains(row.id), title = row.update.title
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle(title, isOn: Binding(get: { row.isWanted }, set: { all.want(row.id, $0) }))
                    .toggleStyle(.tickAlone).accessibilityLabel(say("Update \(title)")).disabled(all.isWorking)
                Text(title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 8)
                if row.problem != nil {
                    Button(say("Try Again")) { run(only: row.id) }.disabled(all.isWorking)
                }
                WordLink(
                    title: isOpen ? say("Hide changes") : say("What changed"),
                    label: isOpen ? say("Hide what changed in \(title)") : say("What changed in \(title)")
                ) { folded.formSymmetricDifference([row.id]) }
            }
            UpdateNotes(asks: row.update.asks, isEdited: row.update.isEdited)
            if let problem = row.problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
            if isOpen { changes(row.update) }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
    }

    @ViewBuilder private func changes(_ update: GalleryUpdate) -> some View {
        switch update.what {
        case .skill(_, let old, let new): SkillCompare(old: old.skill.words, new: new.words, maxHeight: 160, showsSameText: false)
        case .theme(_, let item):
            Text(item.description).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            OnlineThemePicture(shell: shell, item: item).frame(height: 120).clipShape(Rounded(Theme.cardRadius))
                .accessibilityHidden(true)
        case .package(_, let parts):
            ForEach(parts, id: \.self) { part in
                let id =
                    switch part {
                    case .skill(let id), .connector(let id): id
                    }
                if let item = shell.skills?.gallery.first(where: { $0.id == id }) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).words(13, .medium).foregroundStyle(Theme.ink)
                        Text(item.description).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    if case .skill(let new) = item.what { SkillCompare(old: nil, new: new.words, maxHeight: 200) }
                }
            }
        }
    }
}

/// Why an update needs a second look.
struct UpdateNotes: View {
    let asks: [String]
    let isEdited: Bool

    var body: some View {
        ForEach(asks, id: \.self) { ask in
            Label(ask, sign: "exclamationmark.triangle").words(12).foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
        if isEdited {
            Text(say("Yours has other words than the Gallery's. They stay in its earlier versions.")).words(12)
                .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A package that has new parts. Its page shows them, each with a tick.
struct PackageUpdateRow: View {
    let package: Package
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PackageIcon(package: package, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(package.title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Text(say("New version, asks for more")).words(12).foregroundStyle(Theme.warning).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(say("Update"), action: open).buttonStyle(.quiet).accessibilityLabel(say("Update \(package.title)"))
        }
        .padding(.vertical, 8).padding(.horizontal, 10).accessibilityElement(children: .contain)
    }
}
