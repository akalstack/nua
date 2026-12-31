import Foundation

/// Everything a theme changes at once, with a name. The sites somebody chose for the new tab and which parts of it are
/// shown belong to the person, and no theme touches them.
public struct BrowserTheme: Identifiable, Equatable, Sendable {
    /// Who made a picture that is not the person's own. Shown with the theme and kept in its file.
    public struct Credit: Hashable, Sendable, Codable {
        public var title: String, maker: String, license: String
        /// Where it was found, for reading only.
        public var address: String?

        public init(title: String, maker: String, license: String, address: String? = nil) {
            func short(_ text: String) -> String { String(text.filter { !$0.isNewline }.prefix(200)) }
            (self.title, self.maker, self.license) = (short(title), short(maker), short(license))
            self.address = address.map { String($0.prefix(500)) }
        }
    }

    /// The Gallery's one it came from. It is not in a file to give to others.
    public struct Origin: Equatable, Sendable, Codable {
        public var id: String, version: Int, hash: String
        public init(id: String, version: Int, hash: String) { (self.id, self.version, self.hash) = (id, version, hash) }
    }

    public let id: String
    public private(set) var name: String
    public private(set) var maker: String
    public private(set) var line: String
    public private(set) var look: Look
    public private(set) var credits: [Credit] = []
    public private(set) var origin: Origin?

    public static let mostName = 40

    public init(
        id: String = UUID().uuidString, name: String, maker: String = "", line: String = "", look: Look, credits: [Credit] = [],
        origin: Origin? = nil
    ) {
        self.id = id
        self.name = Self.clean(name, Self.mostName)
        if self.name.isEmpty { self.name = say("My theme") }
        (self.maker, self.line) = (Self.clean(maker, 60), Self.clean(line, 160))
        (self.look, self.credits, self.origin) = (look.asTheme, Array(credits.prefix(12)), origin)
    }

    /// One line that cannot be mistaken for something else, such as by letters that change the direction.
    private static func clean(_ text: String, _ most: Int) -> String {
        let plain = text.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .control
        }
        return String(String(String.UnicodeScalarView(plain)).trimmingCharacters(in: .whitespacesAndNewlines).prefix(most))
    }

    public func renamed(_ name: String) -> BrowserTheme {
        BrowserTheme(id: id, name: name, maker: maker, line: line, look: look, credits: credits, origin: origin)
    }
}

extension Look {
    /// Without what belongs to the person.
    fileprivate var asTheme: Look {
        var theme = self
        theme.newTab = NewTabLook()
        theme.newTab.background = newTab.background
        if newTab.background == .picture { theme.newTab.picture = newTab.picture }
        return theme
    }

    /// Looks like the theme and keeps what belongs to the person, also their own picture of the new tab for later.
    public func wearing(_ theme: BrowserTheme) -> Look {
        var look = theme.look
        let picture = look.newTab.picture ?? newTab.picture, background = look.newTab.background
        look.newTab = newTab
        (look.newTab.picture, look.newTab.background) = (picture, background)
        return look
    }

    public func isWearing(_ theme: BrowserTheme) -> Bool { asTheme == theme.look }

    /// The same look with files of other names. A picture without a new one is left out.
    public func withFiles(_ new: [String: PlacedPicture]) -> Look {
        func moved(_ old: PlacedPicture) -> PlacedPicture? {
            guard var picture = new[old.file] else { return nil }
            picture.place(scale: old.scale, x: old.x, y: old.y)
            return picture
        }
        func moved(_ old: ThemePicture) -> ThemePicture? {
            let dark = old.dark.flatMap { moved($0) as PlacedPicture? }
            guard let light = (moved(old.light) as PlacedPicture?) ?? dark else { return nil }
            return ThemePicture(light, dark: dark, opacity: old.chosenOpacity)
        }
        var look = self
        for place in PicturePlace.allCases {
            if let old = picture(at: place) { look.setPicture(moved(old), at: place) }
        }
        if newTab.background != .picture { look.newTab.picture = nil }
        look.figure = figure.flatMap { old in
            new[old.file].flatMap { ThemeFigure(file: $0.file, size: old.size) }.map {
                var figure = $0
                (figure.isInSidebar, figure.isOnNewTab) = (old.isInSidebar, old.isOnNewTab)
                return figure
            }
        }
        return look
    }
}

extension BrowserTheme: Codable {
    private enum Key: String, CodingKey { case id, name, maker, line, look, credits, origin }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: Key.self)
        self.init(
            id: (try? file.decode(String.self, forKey: .id)).map { String($0.prefix(60)) } ?? UUID().uuidString,
            name: (try? file.decode(String.self, forKey: .name)) ?? "",
            maker: (try? file.decode(String.self, forKey: .maker)) ?? "",
            line: (try? file.decode(String.self, forKey: .line)) ?? "", look: try file.decode(Look.self, forKey: .look),
            credits: ((try? file.decode([Credit].self, forKey: .credits)) ?? []).map {
                Credit(title: $0.title, maker: $0.maker, license: $0.license, address: $0.address)
            }, origin: try? file.decode(Origin.self, forKey: .origin))
    }

    public func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Key.self)
        try file.encode(id, forKey: .id)
        try file.encode(name, forKey: .name)
        try file.encode(maker, forKey: .maker)
        try file.encode(line, forKey: .line)
        try file.encode(look, forKey: .look)
        if !credits.isEmpty { try file.encode(credits, forKey: .credits) }
        try file.encodeIfPresent(origin, forKey: .origin)
    }
}

/// A theme as one file to give to others: a list of values and its pictures. A font is only named in it, never copied.
/// Nothing in it can run, and an address in it is never opened.
public struct ThemeFile: Sendable {
    public enum Problem: Error, Equatable {
        case tooLarge, notATheme
        /// Made by a version that knows more.
        case tooNew

        public var words: String {
            switch self {
            case .tooLarge: say("This file is too large for a theme.")
            case .notATheme: say("This file isn't a theme for Nua.")
            case .tooNew: say("This theme needs a newer version of Nua.")
            }
        }
    }

    public static let ending = OldName.themeFile
    public static let mostBytes = 60_000_000, mostPicture = 20_000_000, mostPictures = 9
    static let version = 1

    public let theme: BrowserTheme
    /// As they came. They still have to be made anew before anything draws them.
    public let pictures: [String: Data]

    public init(_ theme: BrowserTheme, pictures: [String: Data]) { (self.theme, self.pictures) = (theme, pictures) }

    private struct Content: Codable {
        var version: Int
        var theme: BrowserTheme
        var pictures: [String: String]
        enum CodingKeys: String, CodingKey { case version = "selancarTheme", theme, pictures }
    }

    public init(_ data: Data) throws(Problem) {
        guard data.count <= Self.mostBytes else { throw .tooLarge }
        struct Head: Decodable {
            let version: Int
            enum CodingKeys: String, CodingKey { case version = "selancarTheme" }
        }
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.version > 0 else { throw .notATheme }
        guard head.version <= Self.version else { throw .tooNew }
        guard let content = try? JSONDecoder().decode(Content.self, from: data) else { throw .notATheme }
        let wanted = content.theme.look.files
        guard wanted.count <= Self.mostPictures else { throw .tooLarge }
        var pictures: [String: Data] = [:]
        for (name, text) in content.pictures where wanted.contains(name) {
            guard text.utf8.count <= Self.mostPicture * 4 / 3 + 4 else { throw .tooLarge }
            pictures[name] = Data(base64Encoded: text)
        }
        // A name of its own, so it never takes the place of another theme.
        let theme = content.theme
        self.init(
            BrowserTheme(name: theme.name, maker: theme.maker, line: theme.line, look: theme.look, credits: theme.credits),
            pictures: pictures)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(
            Content(version: Self.version, theme: theme, pictures: pictures.mapValues { $0.base64EncodedString() }))
    }
}

/// The whole themes that come with Selancar. Their pictures are laid in the folder of the profile when somebody uses one.
extension ThemeScene {
    public var name: String {
        switch self {
        case .nightCity: say("Night City")
        case .cherryBlossom: say("Cherry Blossom")
        case .rainyDay: say("Rainy Day")
        case .arcade: say("Arcade")
        case .paper: say("Paper")
        case .deepSea: say("Deep Sea")
        case .carbon: say("Carbon")
        case .nightDrive: say("Night Drive")
        case .orbit: say("Orbit")
        case .summit: say("Summit")
        }
    }

    public var line: String {
        switch self {
        case .nightCity: say("A skyline with a big moon")
        case .cherryBlossom: say("Spring, a mountain and falling petals")
        case .rainyDay: say("City lights behind a wet window")
        case .arcade: say("Pixels, neon and a low sun")
        case .paper: say("Warm paper and quiet lines")
        case .deepSea: say("Coral, small fish and soft light")
        case .carbon: say("Carbon with a red line")
        case .nightDrive: say("A fast car on a mountain road")
        case .orbit: say("A planet and a waiting rocket")
        case .summit: say("Sharp peaks in storm and sun")
        }
    }

    /// The first says what is active. The others are those of the picture, so that what lies on it belongs to it.
    private var colors: [UInt32] {
        switch self {
        case .nightCity: [0xC04A9A, 0x5A4FC0, 0x4350B0]
        case .cherryBlossom: [0xC9447C, 0x8A62B4, 0x6E6CB8]
        case .rainyDay: [0x1F7F8C, 0x55788A]
        case .arcade: [0xA13BC4, 0x5F48C8]
        case .paper: [0xB4532C, 0x8E7448, 0x86734F]
        case .deepSea: [0x0E7C86, 0x1F6FA6]
        case .carbon: [0xC4202A, 0x6A6E75, 0x5C6068]
        case .nightDrive: [0xB8472A, 0x4C647C]
        case .orbit: [0x3A6EA5, 0x5C6F82]
        case .summit: [0x2B74B0, 0x5B7894]
        }
    }

    private var style: LookStyle {
        switch self {
        case .nightCity: LookStyle(font: .rounded, corners: 1.1)
        case .cherryBlossom: LookStyle(font: .family("Quicksand"), corners: 1.4)
        case .rainyDay: LookStyle(font: .family("Space Grotesk"), corners: 0.9)
        case .arcade: LookStyle(font: .family("Pixelify Sans"), icons: .pixel, corners: 0.15)
        case .paper: LookStyle(font: .serif, corners: 0.6)
        case .deepSea: LookStyle(font: .system, corners: 1.25)
        case .carbon: LookStyle(font: .system, corners: 0.5)
        case .nightDrive: LookStyle(font: .system, corners: 0.8)
        case .orbit: LookStyle(font: .family("Space Grotesk"), corners: 0.7)
        case .summit: LookStyle(font: .system, corners: 0.4)
        }
    }

    /// The colors, or the letters with the corners, are still those of this one.
    func isOrigin(of colors: Look.Colors, _ style: LookStyle) -> Bool {
        colors.blend?.colors == self.colors.map { Shade($0) }
            || (style.font, style.corners) == (self.style.font, self.style.corners)
    }

    /// - Parameter pictures: The painted ones for a place, light and dark.
    public func theme(_ pictures: [PicturePlace: ThemePicture] = [:]) -> BrowserTheme {
        var look = Look(colors: .own(Blend(colors.map { Shade($0) })))
        look.amount = 0.6
        look.style = style
        for (place, picture) in pictures { look.setPicture(picture, at: place) }
        return BrowserTheme(
            id: OldName.themeID + rawValue, name: name, maker: OurName.inFiles, line: line, look: look,
            credits: painters.map {
                .init(
                    title: name, maker: $0,
                    license: isCalculated ? say("drawn for Nua") : say("painted with AI for Nua"))
            })
    }

    /// The shape of a picture for a place, in points, for an AI that draws or paints one.
    public static func size(of place: PicturePlace) -> (width: Double, height: Double) {
        switch place {
        case .sidebar, .chat: (420, 1100)
        case .bar, .newTab: (1600, 1000)
        }
    }

    /// The bar is too low for a scene, and the chat stays quiet.
    public static let places: [PicturePlace] = [.sidebar, .newTab]
}
