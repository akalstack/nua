import Foundation
import NuaCore
import NuaEngine

/// Everything a folder of data brings back, in words, so two versions of the app can be compared on the same folder:
///     Nua --data <folder> --steps "wait:3; kept; quit"
extension Rehearsal {
    static func listKept(_ shell: ShellModel) async {
        func tell(_ kind: String, _ words: [String]) { for word in words { print("kept \(kind):", word) } }
        func text(_ value: some Encodable) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "unreadable"
        }
        let store = shell.store, space = shell.space
        tell("tab", store.tabs.tabs.map { "\($0.isPinned ? "pinned" : "open") \($0.title) \($0.url?.absoluteString ?? "-")" })
        tell("group", store.tabs.groups.map { "\($0.name) \($0.color) \($0.id.number)" })
        tell(
            "bookmark",
            space.library.bookmarks.found.map { "\($0.folder)/\($0.bookmark.title) \($0.bookmark.url?.absoluteString ?? "-")" })
        tell("visit", await space.library.history.pages(limit: 500).map { "\($0.title) \($0.url.absoluteString)" }.sorted())
        tell("look", [text(space.look.look), "\(shell.look.appearance)"] + space.look.saved.map { "\($0.id) \($0.name)" })
        tell("search", [text(space.search.choice)])
        tell("quick link", space.quickLinks.book.links.map(text))
        tell("macro", space.macros.all.map { "\(space.macros.choices.isOn($0.id) ? "on" : "off") \(text($0))" })
        tell("routine", shell.profile.routines?.all.map { "\($0.routine.id) \($0.routine.plan)" } ?? [])
        tell(
            "chat",
            (shell.chats?.recentIDs ?? []).compactMap { shell.chats?.models[$0] }.map {
                "\($0.id) \($0.title) \($0.entries.count)"
            })
        tell("skill", shell.skills?.all.map(\.name).sorted() ?? [])
        await space.extensions.refresh()
        tell("extension", space.extensions.list.map { "\($0.name) \($0.id) \($0.version) \($0.isOn ? "on" : "off")" })
        // Only what is made up lies there. Nobody is asked for a finger.
        if LaunchOptions.usesPretendKeychain {
            space.passwords.identify = { true }
            await space.passwords.unlock()
        }
        for login in space.passwords.logins.saved {
            let isReadable = await space.passwords.password(of: login)?.value.hasSuffix("-made-up-secret") ?? false
            tell("password", ["\(login.site) \(login.username) \(isReadable ? "readable" : "NOT READABLE")"])
        }
        tell("settings", ["start \(Preferences.startChoice)", "setup seen \(Preferences.hasSeenSetup)"])
        fflush(stdout)
    }
}
