/// Google Cast. The list of devices is a `PageSheet` of the kind "cast". The engine looks for devices from the moment it opens
/// until it is closed and nothing is cast.
public protocol CastEngine: AnyObject {
    /// What this profile casts now. Again whenever it changes, and empty at the end.
    var castingChanged: ([Casting]) -> Void { get set }
    func stopCasting(_ id: Casting.ID)
}

public struct Casting: Equatable, Sendable, Decodable, Identifiable {
    public var id: String
    /// The name its owner gave it.
    public var device: String
    public init(id: String, device: String) { (self.id, self.device) = (id, device) }
}

/// A page whose tab can be cast.
public protocol CastPage: PageEngine {
    func showCastList()
}
