import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Which models of an AI are listed, and how.
extension AppTests {
    @Suite struct ModelListTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let center: AICenter
        private var core: AICore { center.shared }

        init() async throws {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            center = try #require(shell.center)
            _ = try await center.open()
            await center.look()
            (core.modelLists, core.favorites) = ([:], [])
            core.reported.append(Self.source(["opus", "sonnet", "haiku"], older: ["old opus"]))
        }

        private static func source(_ models: [String], older: [String] = []) -> AISource {
            var source = AISource(provider: .claude, name: "Claude", isReady: true)
            source.models =
                models.map { AISource.Model(id: $0, name: $0.capitalized, isDefault: $0 == models.first) }
                + older.map { AISource.Model(id: $0, name: $0.capitalized, isOlder: true) }
            return source
        }

        private func claude() throws -> AISource { try #require(center.sources.first { $0.provider == .claude }) }
        private func model(_ id: String) throws -> AISource.Model { try #require(try claude().models.first { $0.id == id }) }
        private func claude(_ model: String?) -> AiChoice {
            AiChoice(kind: .claudeCode, connection: nil, model: model, effort: nil, fast: false)
        }

        /// The next look says something else.
        private func reports(_ source: AISource) {
            core.reported = core.reported.map { $0.id == source.id ? source : $0 }
        }

        /// What the list of a chat shows of Claude.
        private func listed(_ query: String = "") -> [String] {
            shell.picker.query = query
            shell.listModels()
            defer { shell.picker.query = "" }
            return shell.picker.models.filter { $0.source?.provider == .claude && !$0.isFavorite }.compactMap {
                if case .model(let model?) = $0.kind { $0.source?.title(of: model) } else { nil }
            }
        }

        @Test func `new models appear after a change, and stay hidden once all were hidden`() throws {
            core.setHidden(true, try model("haiku"), of: try claude())
            core.moveModel(try model("sonnet"), by: -1, of: try claude())
            #expect(listed() == ["Sonnet", "Opus"])
            reports(Self.source(["opus", "opus next", "sonnet", "haiku"], older: ["old opus"]))
            #expect(listed() == ["Sonnet", "Opus", "Opus Next"])
            core.hideAll(of: try claude())
            reports(Self.source(["opus", "brand new", "sonnet"]))
            #expect(listed().isEmpty && !shell.picker.models.contains { $0.source?.provider == .claude }, "the AI goes too")
            core.resetModels(of: try claude())
            #expect(listed() == ["Opus", "Brand New", "Sonnet"] && core.modelLists.isEmpty)
        }

        @Test func `the model new chats begin with cannot be hidden before another one is chosen`() throws {
            center.changeSettings { $0.defaultAi = claude("opus") }
            #expect(core.isForNewChats(try model("opus"), of: try claude()))
            core.setHidden(true, try model("opus"), of: try claude())
            #expect(core.modelLists.isEmpty)
            core.hideAll(of: try claude())
            #expect(listed() == ["Opus"])
            center.changeSettings { $0.defaultAi = claude("sonnet") }
            core.setHidden(true, try model("opus"), of: try claude())
            #expect(try model("opus").isHidden)
        }

        @Test func `who never chose a model does not get a hidden one`() throws {
            core.setHidden(true, try model("opus"), of: try claude())
            #expect(center.choice(for: try claude()).model == "sonnet")
            core.setHidden(false, try model("opus"), of: try claude())
            #expect(center.choice(for: try claude()).model == nil, "it follows the default of its AI again")
        }

        @Test func `a hidden model goes on where it is used, and search finds it`() throws {
            core.setHidden(true, try model("haiku"), of: try claude())
            #expect(!listed().contains("Haiku") && listed("haiku") == ["Haiku"])
            shell.store.openNewTab(from: .keyboard)
            shell.input?.ai = claude("haiku")
            #expect(center.name(of: claude("haiku")) == "Claude · Haiku" && shell.currentAIName == "Claude · Haiku")
            #expect(listed().contains("Haiku"))
            let row = try #require(shell.picker.models.first { $0.id == "claude haiku" })
            let haiku = try model("haiku")
            #expect(shell.isChosen(row) && row.kind == .model(haiku) && haiku.isHidden)
        }

        @Test func `hiding a favorite in the list takes its star, and Undo brings both back`() throws {
            shell.store.openNewTab(from: .keyboard)
            core.favorites = ["claude sonnet", "claude opus"]
            _ = listed()
            let row = try #require(shell.picker.models.first { $0.id == "claude sonnet" })
            shell.setHidden(true, row)
            #expect(core.favorites == ["claude opus"] && !listed().contains("Sonnet"))
            #expect(shell.notice?.text.contains("Sonnet") == true && shell.undoRemoval())
            #expect(core.favorites == ["claude sonnet", "claude opus"] && listed().contains("Sonnet"))
        }

        @Test func `nothing is lost while an AI is signed out or its list cannot be loaded`() throws {
            core.favorites = ["claude haiku"]
            core.setHidden(true, try model("sonnet"), of: try claude())
            core.changeModels(of: try claude()) { $0.setName("Quick", of: "haiku") }
            core.moveModel(try model("haiku"), by: -5, of: try claude())
            #expect(listed() == ["Quick", "Opus"])
            var gone = Self.source([])
            (gone.isReady, gone.problem) = (false, "Not signed in")
            reports(gone)
            #expect(listed().isEmpty)
            reports(Self.source(["opus", "sonnet", "haiku"]))
            #expect(listed() == ["Quick", "Opus"] && core.favorites == ["claude haiku"])
            #expect(center.name(of: claude("haiku")) == "Claude · Quick")
            #expect(AIModels.name(of: claude("haiku")) == "Claude · Haiku", "what a chat records")
        }

        @Test func `a wrong ID is not added, and the AI says why`() async throws {
            let api = try #require(center.sources.first { $0.provider == .other })
            let refused = await #expect(throws: EngineError.self) { try await center.tryModel("wrong", of: api) }
            #expect(AICenter.words(try #require(refused)).contains("does not exist"), "\(refused as Any)")
            #expect(core.modelLists.isEmpty)
            core.changeModels(of: api) { $0.add(.init(id: "wrong but there")) }
            let added = try await center.tryModel("right", of: api)
            core.changeModels(of: api) { $0.add(added) }
            let now = try #require(center.source(of: center.choice(for: api)))
            #expect(now.models.suffix(2).map(\.isAdded) == [true, true])
            core.removeAdded(try #require(now.models.last), of: now)
            #expect(core.modelLists[api.id]?.added.map(\.id) == ["wrong but there"])
        }

        @Test func `one that was added is not taken for gone, and its AI may name it later`() throws {
            core.changeModels(of: try claude()) { $0.add(.init(id: "secret")) }
            center.changeSettings { $0.defaultAi = claude("secret") }
            #expect(core.dropPicks(from: try claude()) == nil && center.model(of: claude("secret"))?.isAdded == true)
            core.resetModels(of: try claude())
            #expect(try model("secret").isAdded, "new chats begin with it")
            reports(Self.source(["opus", "secret"]))
            let secret = try model("secret")
            #expect(try !secret.isAdded && claude().models.count == 2)
        }

        @Test func `every model has its switch, its menu and its real name`() async throws {
            center.changeSettings { $0.defaultAi = claude("opus") }
            core.changeModels(of: try claude()) { $0.setName("Quick", of: "haiku") }
            let words = await AccessibilityTree.checkWindow(
                "Models of one AI", ModelsSheet(center: center, id: "claude") {}.environment(shell.motion))
            for name in ["Opus", "Sonnet", "Quick", "Old Opus"] {
                #expect(words.items.contains { $0.name == "List \(name)" }, "\(words)")
            }
            #expect(words.items.contains { $0.value.contains("Haiku · haiku") }, "\(words)")
        }
    }
}
