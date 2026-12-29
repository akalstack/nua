import Foundation

/// The ready themes that change the whole browser, each with one scene: a tall picture for the sidebar and a wide one for
/// the new tab, by day and by night. Their paintings come with the app, in `Resources/Themes`.
public enum ThemeScene: String, CaseIterable, Sendable, Codable {
    // In the order people see them, strong and soft ones in turns. The pink ones come last: the owner on 2026-12-29, "dont make
    // the pinky theme on the first one".
    case deepSea = "deep-sea", carbon, rainyDay = "rainy-day", nightDrive = "night-drive", paper, orbit, arcade, summit
    case nightCity = "night-city", cherryBlossom = "cherry-blossom"

    /// The file of a painting, without its ending.
    public func painting(_ place: PicturePlace, isDark: Bool) -> String {
        "\(rawValue)-\(place == .newTab || place == .bar ? "wide" : "tall")-\(isDark ? "dark" : "light")"
    }

    /// Calculated from its shapes and not painted by an AI.
    public var isCalculated: Bool { self == .carbon }

    /// What painted them, see the note beside the files.
    public var painters: [String] {
        switch self {
        case .nightCity, .cherryBlossom: ["Antigravity"]
        case .rainyDay, .arcade, .paper, .deepSea: ["Antigravity", "FLUX.2 Klein"]
        case .nightDrive, .orbit, .summit: ["FLUX.2 Klein"]
        case .carbon: ["Selancar"]
        }
    }
}
