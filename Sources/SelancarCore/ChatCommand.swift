import Foundation

/// What Selancar itself does behind "/" in the input of a chat. Each one only leads to what a button or a menu does.
/// The word that is typed stays the same in every language.
public enum ChatCommand: String, CaseIterable, Sendable {
    case clear, stop, goOn = "continue", model, mode, tabs, copy, replay, rename, close, full, delete, skills, settings, help

    /// How it is typed, without the "/". No new skill gets one of these names, see `RESERVED` in `core/src/skills/mod.rs`.
    public var name: String { rawValue }
    public var names: [String] { self == .clear ? [name, "new"] : [name] }

    private var facts: (about: String, symbol: String, words: String) {
        switch self {
        case .clear:
            (say("Start a new chat here. This one stays in your tasks"), "square.and.pencil", say(search: "fresh reset empty"))
        case .stop: (say("Stop what AI does now"), "stop.circle", say(search: "end cancel halt"))
        case .goOn: (say("Let AI continue"), "play.circle", say(search: "resume go on"))
        case .model: (say("Choose who answers"), "sparkles", say(search: "ai provider switch"))
        case .mode: (say("Choose what AI may do without asking"), "hand.raised", say(search: "permission access auto"))
        case .tabs: (say("Add open tabs to your question"), "square.on.square", say(search: "add share page"))
        case .copy: (say("Copy the last answer"), "doc.on.doc", say(search: "clipboard answer"))
        case .replay: (say("Watch this task again"), "play.rectangle", say(search: "watch film steps"))
        case .rename: (say("Give this chat a name"), "pencil", say(search: "name title"))
        case .close: (say("Close the tabs AI opened"), "xmark.square", say(search: "tabs tidy"))
        case .full:
            (say("Switch between the full chat and the page"), "arrow.left.arrow.right", say(search: "big wide panel page"))
        case .delete: (say("Delete this chat"), "trash", say(search: "remove erase"))
        case .skills: (say("See and add skills"), "text.book.closed", say(search: "gallery"))
        case .settings: (say("Settings of AI"), "gearshape", say(search: "preferences options"))
        case .help: (say("See all of these commands"), "questionmark.circle", say(search: "commands list what"))
        }
    }

    /// One line that says what it does.
    public var about: String { facts.about }
    public var symbol: String { facts.symbol }
    /// Other words that find it, of every language of the app.
    var words: String { facts.words }

    /// The command of the menus that does the same. Its keys stand beside this one.
    public var twin: BrowserCommand? {
        switch self {
        case .clear: .newChat
        case .stop: .stopAnswer
        case .full: .toggleFullChat
        case .skills: .showSkills
        default: nil
        }
    }

    /// How well it fits, on the scale of `SkillItem`. Only the beginning of a word counts and never a word with a typo,
    /// because Return runs it at once.
    func score(_ query: String) -> Int? {
        let query = query.lowercased()
        if names.contains(query) { return 100 }
        if names.contains(where: { $0.hasPrefix(query) }) { return 17 }
        return words.lowercased().split(separator: " ").contains { $0.hasPrefix(query) } ? 16 : nil
    }
}

/// A row of the list behind "/": something Selancar does, or a skill.
public struct SlashRow: Identifiable, Equatable, Sendable {
    public enum Item: Equatable, Sendable {
        case command(ChatCommand)
        case skill(SkillItem)
    }
    public let item: Item
    /// Above the first row of its part. Not while searching: then the best match comes first.
    public var heading: String?
    /// A skill that is called like a command, so it has to say what it is.
    public var hasTwin = false

    public var id: String {
        switch item {
        case .command(let command): "/" + command.name
        case .skill(let skill): skill.id
        }
    }
    public var skill: SkillItem? { if case .skill(let skill) = item { skill } else { nil } }
    public var skillRow: SkillItem.Row? { skill.map { SkillItem.Row(skill: $0, heading: heading) } }
    public var command: ChatCommand? { if case .command(let command) = item { command } else { nil } }

    /// - Parameter commands: Those that make sense now.
    public static func rows(
        commands: [ChatCommand], skills: [SkillItem], on url: URL?, recent: [String] = [], query: String = ""
    ) -> [SlashRow] {
        let query = query.trimmingCharacters(in: .whitespaces)
        func isTwin(_ skill: SkillItem) -> Bool {
            commands.contains { $0.names.contains(skill.name) || $0.names.contains(skill.title.lowercased()) }
        }
        guard !query.isEmpty else {
            return commands.enumerated().map { SlashRow(item: .command($1), heading: $0 == 0 ? say("Commands") : nil) }
                + SkillItem.rows(skills, on: url, recent: recent).map {
                    SlashRow(item: .skill($0.skill), heading: $0.heading, hasTwin: isTwin($0.skill))
                }
        }
        let mine = commands.compactMap { command in
            command.score(query).map { (score: $0, row: SlashRow(item: .command(command))) }
        }
        let theirs = SkillItem.scored(skills, on: url, query: query).map {
            (score: $0.score, row: SlashRow(item: .skill($0.skill), hasTwin: isTwin($0.skill)))
        }
        // Of equal ones the command comes first, and every part keeps its own order.
        return (mine + theirs).enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element.row)
    }
}
