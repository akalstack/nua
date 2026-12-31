import Foundation

/// Whether Selancar offers to move itself to Applications: once, when it was opened from where it was downloaded.
public struct MovingIn: Equatable, Sendable {
    /// `beside`: in Applications already, next to one that still has the file name from before 0.2.0.
    public enum Place: Equatable, Sendable { case diskImage, downloads, beside }
    /// An update keeps the file name it finds, because the Dock, the command for the terminal and other apps lead there.
    /// macOS shows both as Nua, see Resources/Info.plist.
    public static let fileName = "Nua.app", oldFileName = OldName.appFile

    public let place: Place
    public let from: URL
    public let to: URL

    /// - Parameters:
    ///   - app: Where it really lies. macOS may show a copy elsewhere to an app that was just downloaded.
    ///   - isReadOnly: The disk it lies on cannot be written to.
    ///   - installed: The versions of those that are ours in Applications, by their file names.
    ///   - isTaken: Something of somebody else has our file name there.
    public init?(
        app: URL, home: URL, isReadOnly: Bool, version: String, installed: [String: String] = [:], isTaken: Bool = false,
        applications: URL = URL(filePath: "/Applications", directoryHint: .isDirectory)
    ) {
        let path = app.standardizedFileURL.path
        // The older place comes first, so that there is only ever one, and everything that leads to it goes on.
        let name = installed[Self.oldFileName] != nil || isTaken ? Self.oldFileName : Self.fileName
        guard app.pathExtension == "app" else { return nil }
        if isReadOnly, path.hasPrefix("/Volumes/") {
            place = .diskImage
        } else if path.hasPrefix(home.appending(path: "Downloads").standardizedFileURL.path + "/") {
            place = .downloads
        } else if path == applications.appending(path: Self.fileName).standardizedFileURL.path, name != Self.fileName, !isTaken {
            place = .beside
        } else {
            return nil
        }
        // A newer one is never replaced by an older one.
        if let other = installed[name], version.compare(other, options: .numeric) == .orderedAscending { return nil }
        from = app
        to = applications.appending(path: name, directoryHint: .isDirectory)
    }
}
