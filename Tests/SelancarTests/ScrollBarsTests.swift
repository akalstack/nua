import Foundation
import Testing

@testable import Selancar

extension AppTests {
    @Suite struct ScrollBarsTests {
        @Test func `scroll bars are thin unless somebody chose Always`() throws {
            let name = "nua.tests.scrollbars.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            func stored() -> String? { defaults.persistentDomain(forName: name)?[ScrollBars.key] as? String }

            ScrollBars.prefer(in: defaults)
            let registered = defaults.volatileDomain(forName: UserDefaults.registrationDomain)[ScrollBars.key] as? String
            #expect(registered == "WhenScrolling")
            #expect(stored() == nil, "nothing is written into the settings")

            defaults.set("Automatic", forKey: ScrollBars.key)
            ScrollBars.prefer(in: defaults)
            #expect(defaults.string(forKey: ScrollBars.key) == "WhenScrolling")
            #expect(stored() == "Automatic", "what is stored stays")

            // Chosen while the app runs.
            defaults.set("Always", forKey: ScrollBars.key)
            ScrollBars.prefer(in: defaults)
            let chosen = defaults.string(forKey: ScrollBars.key)
            #expect(chosen == "Always")
        }
    }
}
