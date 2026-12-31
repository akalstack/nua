import CSelancarBridge
import Foundation
import SelancarEngine

extension ChromiumEngine: SiteAppEngine {
    public func installed() async -> [SiteApp] {
        await ready()
        guard let text = try? await answer({ bridge.apps_list(id, $0, $1) }) else { return [] }
        return (try? JSONDecoder().decode([SiteApp].self, from: Data(text.utf8))) ?? []
    }

    public func openApp(_ id: String) { whenReady { [bridge, profile = self.id] in bridge.app_open(profile, id) } }

    public func removeApp(_ id: String) async -> Bool {
        (try? await answer { bridge.app_remove(self.id, id, $0, $1) }) != nil
    }
}

extension ChromiumPage {
    func installAsApp() async -> SiteApp? {
        guard id != 0, let text = try? await answer({ bridge.page_app_install(id, $0, $1) }) else { return nil }
        return try? JSONDecoder().decode(SiteApp.self, from: Data(text.utf8))
    }
}
