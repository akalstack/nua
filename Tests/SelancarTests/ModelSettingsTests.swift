import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// One model for everything, or one for each kind of work.
extension AppTests {
    @Suite struct ModelSettingsTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let center: AICenter

        init() async throws {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            center = try #require(shell.center)
            _ = try await center.open()
            await center.look()
        }

        private func other(_ model: String) throws -> AiChoice {
            var choice = try #require(center.defaultChoice)
            choice.model = model
            return choice
        }

        private var button: CGRect { CGRect(x: 600, y: 300, width: 160, height: 28) }

        @Test func `one model does everything until the person takes them apart, and both ways are remembered`() async throws {
            let first = try #require(center.defaultChoice)
            #expect([AiWork.chats, .routines, .quickJobs].allSatisfy { center.choice(for: $0) == first })
            let quick = try other("small")
            shell.set(quick, for: .quickJobs)
            #expect(center.choice(for: .quickJobs) == first, "it is one for everything still")
            center.changeSettings { $0.modelsApart = true }
            #expect(center.choice(for: .quickJobs) == quick && center.choice(for: .routines) == first)
            shell.choose(try other("large"))
            #expect(center.choice(for: .quickJobs) == quick && center.choice(for: .routines)?.model == "large")
            center.changeSettings { $0.modelsApart = false }
            #expect(center.choice(for: .quickJobs)?.model == "large" && center.settings?.quickAi == quick)
        }

        @Test func `a model that is gone does not hand its work to another one`() async throws {
            center.changeSettings { $0.modelsApart = true }
            shell.set(AiChoice(kind: .api, connection: "gone", model: "small", effort: nil, fast: false), for: .quickJobs)
            #expect(center.choice(for: .quickJobs)?.connection == "gone" && !center.mayAnswer)
            #expect(center.problem(with: .quickJobs)?.contains("no longer there") == true)
            #expect(center.problem(with: .routines) == nil)
            await #expect(throws: ModelMissing.self) { try await center.answerOnce("Anything") }
            let seen = try await PretendAI.shared.seen()
            #expect(!seen.contains("Anything"), "nobody else was asked")
        }

        @Test func `a model on this Mac that was removed leaves its background work waiting`() async throws {
            let id = try #require(center.defaultChoice?.connection)
            await center.removeAPI(id)
            #expect(center.choice(for: .routines)?.connection == id && center.problem(with: .routines) != nil)
        }

        @Test func `the list opens from Settings below its button and chooses for that work only`() async throws {
            center.changeSettings { $0.modelsApart = true }
            shell.openSettings(.ai)
            let chats = center.defaultChoice
            shell.openModels(for: .routines, below: button)
            #expect(shell.picker.searchesModels && shell.picker.models.first?.kind == .sameAsChats(center.name(of: chats!)))
            #expect(shell.isChosen(try #require(shell.picker.models.first)))
            let frame = PickerView.frame(in: window.stage.layout, shell: shell)
            #expect(frame.minY >= button.maxY && frame.minX == button.minX)
            let row = try #require(shell.picker.models.first { if case .model = $0.kind { true } else { false } })
            shell.pick(row)
            #expect(!shell.picker.isOpen && shell.picker.setting == nil)
            #expect(center.settings?.routineAi != nil && center.settings?.quickAi == nil && center.defaultChoice == chats)
            shell.openModels(for: .routines, below: button)
            shell.pick(0)
            #expect(center.settings?.routineAi == nil, "the same as chats again")
        }

        @Test func `a model that cannot use pages is no choice for routines, and says why`() async throws {
            center.changeSettings { $0.modelsApart = true }
            var source = AISource(provider: .other, connection: "x", name: "Reader", isReady: true)
            source.models = [.init(id: "reader", name: "reader", canAct: false)]
            let row = AIList.Row(id: "reader", source: source, kind: .model(source.models[0]))
            shell.openModels(for: .routines, below: button)
            #expect(shell.refusal(source.models[0]) == "Cannot use pages")
            shell.pick(row)
            #expect(shell.picker.isOpen && center.settings?.routineAi == nil)
            shell.closePicker()
            shell.openModels(for: .quickJobs, below: button)
            #expect(shell.refusal(source.models[0]) == nil, "quick jobs only need text")
        }

        /// The owner on 2026-12-29: "it should selected the default effort for each model".
        @Test func `each model begins with its own usual effort`() throws {
            func model(_ id: String, _ usual: String?) -> AISource.Model {
                AISource.Model(id: id, name: id, efforts: ["low", "medium", "high"], defaultEffort: usual)
            }
            let calm = model("calm", "medium"), deep = model("deep", "high")
            #expect(calm.effort(nil) == "medium" && calm.effort("low") == "low" && calm.effort("max") == "medium")
            #expect(model("quiet", nil).effort(nil) == nil, "its AI does not say")
            var picked = try other("calm")
            picked.effort = "low"
            shell.choose(picked)
            var source = try #require(center.source(of: picked))
            source.models = [calm, deep]
            shell.pick(AIList.Row(id: "deep", source: source, kind: .model(deep)))
            let now = try #require(shell.pickedAI)
            #expect(now.model == "deep" && now.effort == nil && deep.effort(now.effort) == "high")
        }

        @Test func `Settings shows one row, or three, first on the AI page`() async throws {
            func words() async -> AccessibilityTree {
                await AccessibilityTree.checkWindow(
                    "Models",
                    SettingsView(shell: shell, center: WindowCenter(), model: SettingsModel(.ai)).frame(width: 900, height: 3000)
                        .environment(shell.motion))
            }
            let one = await words()
            #expect(one.has("Button", "Model for everything") && !one.has("Button", "Model: Routines"), "\(one)")
            center.changeSettings { $0.modelsApart = true }
            let three = await words()
            for name in ["Model: Chats", "Model: Routines", "Model: Quick jobs"] {
                #expect(three.has("Button", name), "\(three.items.map(\.name).filter { $0.contains("odel") })")
            }
        }
    }
}
