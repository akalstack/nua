import Foundation

/// A site with a window and an icon in the Dock of its own, and the sign-ins of the profile it was made in.
public struct SiteApp: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let url: String
    /// Only after it was asked for: false when it was there already.
    public var isNew: Bool?

    public init(id: String, name: String, url: String, isNew: Bool? = nil) {
        (self.id, self.name, self.url, self.isNew) = (id, name, url, isNew)
    }
}

/// The apps of one profile.
public protocol SiteAppEngine: AnyObject {
    func installed() async -> [SiteApp]
    func openApp(_ id: String)
    /// - Returns: Whether it is gone.
    func removeApp(_ id: String) async -> Bool
}
