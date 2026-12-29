import Foundation

/// Whether Selancar offers to move itself to Applications: once, when it was opened from where it was downloaded.
public struct MovingIn: Equatable, Sendable {
    public enum Place: Equatable, Sendable { case diskImage, downloads }

    public let place: Place
    public let from: URL
    public let to: URL

    /// - Parameters:
    ///   - app: Where it really lies. macOS may show a copy elsewhere to an app that was just downloaded.
    ///   - isReadOnly: The disk it lies on cannot be written to.
    ///   - other: The version of a Selancar in Applications, if there is one.
    public init?(
        app: URL, home: URL, isReadOnly: Bool, version: String, other: String?,
        to: URL = URL(filePath: "/Applications/Selancar.app", directoryHint: .isDirectory)
    ) {
        let path = app.standardizedFileURL.path
        guard app.pathExtension == "app" else { return nil }
        if isReadOnly, path.hasPrefix("/Volumes/") {
            place = .diskImage
        } else if path.hasPrefix(home.appending(path: "Downloads").standardizedFileURL.path + "/") {
            place = .downloads
        } else {
            return nil
        }
        // A newer one is never replaced by an older one.
        if let other, version.compare(other, options: .numeric) == .orderedAscending { return nil }
        from = app
        self.to = to
    }
}
