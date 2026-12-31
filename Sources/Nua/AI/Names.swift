import Foundation
import NuaAI
import NuaCore

// Both the interface and the core have chats. Here "Core" is what the AI core says, and the plain names are what the
// interface shows.
typealias CoreChat = NuaAI.Chat
typealias CoreMessage = NuaAI.Message
typealias CoreStep = NuaAI.Step
typealias CoreQuestion = NuaAI.Question
typealias CoreStatus = NuaAI.Status

// For files that only know the interface's chats.
typealias AIChoice = NuaAI.AiChoice
typealias AIMode = NuaAI.Mode
typealias FullAccess = NuaAI.FullAccessInfo
typealias CoreEnding = NuaAI.Ending

// Most answers say only one or two things.
nonisolated extension Outcome {
    init(
        tab: TabFacts? = nil, page: [PagePart]? = nil, tabs: [TabFacts]? = nil, opened: TabFacts? = nil,
        found: [NuaAI.Found]? = nil, picture: Data? = nil, before: String? = nil, after: String? = nil, undo: String? = nil,
        note: String? = nil
    ) {
        self.init(
            tab: tab, page: page ?? [], tabs: tabs ?? [], opened: opened, found: found ?? [], picture: picture, before: before,
            after: after, undo: undo, note: note)
    }
}

nonisolated extension Facts {
    init(tab: TabFacts? = nil, elements: [ElementFacts]? = nil, targetSignedIn: Bool = false, changes: [String]? = nil) {
        self.init(
            tab: tab, elements: elements ?? [], targetSignedIn: targetSignedIn, targetUrl: nil, setting: nil,
            changes: changes ?? [])
    }
}
