/// What a theme changes beside its colors: the letters, the symbols and the corners of the browser itself. Websites never
/// see it, and what keeps people safe keeps the standard one.
public struct LookStyle: Hashable, Sendable {
    public var font = ThemeFont.system
    public var icons = IconSet.standard
    /// How round: 0 is square, 1 the standard, 1.6 as round as it gets.
    public private(set) var corners = 1.0

    public static let cornerRange = 0.0...1.6
    public static let standard = LookStyle()

    public init(font: ThemeFont = .system, icons: IconSet = .standard, corners: Double = 1) {
        (self.font, self.icons) = (font, icons)
        setCorners(corners)
    }

    public mutating func setCorners(_ corners: Double) {
        self.corners = corners.isFinite ? min(max(corners, Self.cornerRange.lowerBound), Self.cornerRange.upperBound) : 1
    }
}

extension LookStyle {
    /// - Parameters:
    ///   - icons: As a file says it. What is not known here any more, such as thin or filled ones, are the standard ones.
    ///   - isOfArcade: The rest of the look still says where it comes from.
    init(font: ThemeFont, icons: String?, corners: Double, isOfArcade: (LookStyle) -> Bool) {
        self.init(font: font, corners: corners)
        if icons == IconSet.ofArcade || icons == IconSet.old && isOfArcade(self) { self.icons = .pixel }
    }
}

/// The letters of the browser.
public enum ThemeFont: Hashable, Sendable {
    /// They come with macOS.
    case system, rounded, serif, typewriter
    /// A family of this Mac, or one that ships with Selancar. Where it is missing, the one of the system takes its place.
    case family(String)

    public static let ofSystem: [ThemeFont] = [.system, .rounded, .serif, .typewriter]

    /// For the file of a theme. A family is only named, never copied.
    public var name: String {
        switch self {
        case .system: say("System")
        case .rounded: say("Rounded")
        case .serif: say("Serif")
        case .typewriter: say("Typewriter")
        case .family(let name): name
        }
    }

    public init?(name: String) {
        if let own = Self.ofSystem.first(where: { $0.name == name }) { self = own; return }
        guard !name.isEmpty, name.count <= 80, !name.hasPrefix("."),
            name.unicodeScalars.allSatisfy({
                $0.properties.isAlphabetic || $0.properties.numericType != nil || " -_&'+.".unicodeScalars.contains($0)
            })
        else { return nil }
        self = .family(name)
    }
}

/// How the symbols of the browser are drawn. Nobody chooses it: every theme has the standard ones, only Arcade and what
/// somebody made from it has pixels (the owner, 2026-12-27).
public enum IconSet: String, CaseIterable, Sendable {
    case standard, pixel

    /// In a file. Older ones said "pixel" for a set that anybody could choose, see `LookStyle.isOfArcade`.
    static let ofArcade = "arcade", old = "pixel"
}
