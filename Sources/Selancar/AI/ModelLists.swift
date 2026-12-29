import Foundation
import SelancarAI
import SelancarCore
import SwiftUI

/// Which models of each AI are listed, in which order and under which name. The rule is `ModelChoices`.
extension AICore {
    /// What stood there before a change, to bring it back.
    struct ModelsBefore {
        fileprivate var lists: ModelLists
        fileprivate var favorites: [String]
    }

    /// Normal ones first, then the older ones, each in the person's order.
    func arranged(_ source: AISource) -> AISource {
        guard let choices = modelLists[source.id], !choices.isUsual else { return source }
        let more = choices.added.filter { added in !source.models.contains { $0.id == added.id } }.map {
            AISource.Model(
                id: $0.id, name: AIModels.readable($0.id), readsPictures: $0.readsPictures, canAct: $0.canAct, isAdded: true)
        }
        let all = Dictionary((source.models + more).map { ($0.id, $0) }) { first, _ in first }
        let models = choices.arranged((source.models + more).map(\.id)).compactMap { id in
            var model = all[id]
            model?.ownName = choices.name(of: id)
            model?.isHidden = choices.isHidden(id)
            return model
        }
        var source = source
        source.models = models.filter { !$0.isOlder } + models.filter(\.isOlder)
        return source
    }

    /// Without this a model its app does not name would count as gone.
    func tellAddedModels(_ core: Core, trying: AddedModel? = nil) {
        let all = reported.flatMap { source in
            (modelLists[source.id]?.added ?? []).map {
                AddedModel(kind: source.kind, connection: source.connection, model: $0.id)
            }
        }
        core.setAddedModels(models: all + (trying.map { [$0] } ?? []))
    }

    // MARK: Changing them

    var modelsNow: ModelsBefore { ModelsBefore(lists: modelLists, favorites: favorites) }

    func bringBack(_ before: ModelsBefore) { (modelLists, favorites) = (before.lists, before.favorites) }

    /// New chats begin with it, so it cannot be hidden.
    func isForNewChats(_ model: AISource.Model, of source: AISource) -> Bool {
        guard let choice = defaultChoice, let mine = self.source(of: choice), mine.id == source.id else { return false }
        return self.model(of: choice)?.id == model.id
    }

    func changeModels(of source: AISource, _ body: (inout ModelChoices) -> Void) {
        var choices = modelLists[source.id] ?? ModelChoices()
        body(&choices)
        modelLists[source.id] = choices.isUsual ? nil : choices
    }

    /// The star of a hidden one goes with it.
    func setHidden(_ isHidden: Bool, _ model: AISource.Model, of source: AISource) {
        guard !isHidden || !isForNewChats(model, of: source) else { return }
        changeModels(of: source) { $0.setHidden(isHidden, model.id, of: source.models.map(\.id)) }
        dropHiddenFavorites(of: source.id)
    }

    func hideAll(of source: AISource) {
        let kept = source.models.first { isForNewChats($0, of: source) }
        changeModels(of: source) { $0.hideAll(except: kept?.id) }
        dropHiddenFavorites(of: source.id)
    }

    private func dropHiddenFavorites(of id: String) {
        guard let source = sources.first(where: { $0.id == id }) else { return }
        let gone = source.models.filter(\.isHidden).flatMap { AIList.keys(source, $0) }
        if favorites.contains(where: gone.contains) { favorites.removeAll(where: gone.contains) }
    }

    func moveModel(_ model: AISource.Model, by steps: Int, of source: AISource) {
        let group = source.models.filter { $0.isOlder == model.isOlder }.map(\.id)
        changeModels(of: source) { $0.move(model.id, by: steps, among: group, of: source.models.map(\.id)) }
    }

    func removeAdded(_ model: AISource.Model, of source: AISource) {
        guard model.isAdded, !isForNewChats(model, of: source) else { return }
        let keys = AIList.keys(source, model)
        changeModels(of: source) { $0.remove(model.id) }
        favorites.removeAll(where: keys.contains)
    }

    /// Back to how its AI says it. One that new chats or other work use stays, or they would lose it.
    func resetModels(of source: AISource) {
        let used = [defaultChoice, settings?.routineAi, settings?.quickAi].compactMap { $0 }
            .filter { $0.kind == source.kind && $0.connection == source.connection }.compactMap(\.model)
        let kept = (modelLists[source.id]?.added ?? []).filter { used.contains($0.id) }
        changeModels(of: source) { choices in
            choices = ModelChoices()
            for model in kept { choices.add(model) }
        }
    }
}

extension AICenter {
    /// Asks the model one short thing. It throws what the AI says when it does not take it.
    func tryModel(_ id: String, of source: AISource) async throws -> ModelChoices.Added {
        _ = try await open()
        guard let core = shared.core else { throw EngineError.AiIsOff }
        if source.provider == .other {
            let report = try await core.tryApiModel(connection: source.connection ?? "", model: id)
            if let problem = report.problem { throw EngineError.Problem(problem: problem) }
            return .init(id: id, canAct: report.model?.canAct ?? true, readsPictures: report.model?.readsPictures ?? false)
        }
        // Known to the core only while it is tried.
        shared.tellAddedModels(core, trying: AddedModel(kind: source.kind, connection: source.connection, model: id))
        defer { shared.tellAddedModels(core) }
        var choice = shared.choice(for: source)
        choice.model = id
        _ = try await answerOnce("Say hello.", by: choice, within: .seconds(90), saysWhy: true)
        // The models of an app read what its other ones read.
        return .init(id: id, readsPictures: source.models.contains(where: \.readsPictures))
    }
}

extension ShellModel {
    /// From the menu of a row. The list stays open and keeps its place.
    func setHidden(_ isHidden: Bool, _ row: AIList.Row) {
        guard case .model(let model?) = row.kind, let source = row.source, let shared = center?.shared else { return }
        let before = shared.modelsNow
        shared.setHidden(isHidden, model, of: source)
        withAnimation(motion.fade) { listModels(keepsPlace: true) }
        guard isHidden else { return }
        offerUndo(say("\(source.title(of: model)) is hidden. Search still finds it.")) { [weak self] in
            shared.bringBack(before)
            if self?.picker.kind == .providers { self?.listModels(keepsPlace: true) }
        }
    }

    /// Settings, with the models of one AI open.
    func editModels(of source: AISource?) {
        closePicker(returnsKeyboard: false)
        openSettings(.ai)
        settingsTab?.model.models = source?.id
    }
}
