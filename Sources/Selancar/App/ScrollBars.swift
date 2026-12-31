import AppKit

/// Thin scroll bars that show while something scrolls, on pages and in our own interface. On "Automatically" macOS draws
/// wide ones that stay as soon as a mouse is connected, and Chromium follows it. Somebody who chose "Always" in System
/// Settings keeps them. Nothing is written into anybody's settings.
@MainActor enum ScrollBars {
    nonisolated static let key = "AppleShowScrollBars"
    private static var isInTheWay = false

    /// Before AppKit and Chromium: AppKit asks once, and after that only when macOS says that something changed.
    static func start() {
        prefer(in: .standard)
        // Added before AppKit adds its own, so what we put in the way is right again when AppKit asks.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleShowScrollBarsSettingChanged"), object: nil, queue: nil
        ) { _ in MainActor.assumeIsolated { prefer(in: .standard) } }
    }

    static func prefer(in defaults: UserDefaults) {
        // For a Mac where nothing is stored. Whatever is stored or given to a start wins over this.
        defaults.register(defaults: [key: "WhenScrolling"])
        if isInTheWay { override(nil, in: defaults) }
        isInTheWay = false
        // "Automatically" stored as such wins over what is registered. Only what a start is given wins over it, and is
        // not kept anywhere.
        if defaults.string(forKey: key) == "Automatic" {
            override("WhenScrolling", in: defaults)
            isInTheWay = true
        }
    }

    private static func override(_ value: String?, in defaults: UserDefaults) {
        var given = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        given[key] = value
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(given, forName: UserDefaults.argumentDomain)
    }
}
