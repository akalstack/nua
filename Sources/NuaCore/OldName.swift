import Foundation

/// Nua was called Selancar until 0.1.2. These names are saved on people's Macs or known to others, so they stay for good:
/// with another one somebody would lose tabs, passwords, permissions, updates or a connected app.
///
/// Everything else is called Nua. A new use of the old name belongs here, and `scripts/old_name.py` fails when it stands
/// anywhere it does not know. docs/name.md says for each what would be lost.
public enum OldName {
    /// The app for macOS: permissions, the default browser, updates and its settings. Also the beginning of names in the
    /// Keychain, of file types and of the log.
    public static let appID = "com.akalstack.selancar"
    /// In Application Support.
    public static let dataFolder = "Selancar"
    /// What an update leaves as it is, because the Dock and other apps lead there.
    public static let appFile = "Selancar.app"
    /// The program that other AI apps start. Its path is in their settings.
    public static let helper = "selancar-mcp"
    /// Our entry in the settings of AI apps that were connected before 0.2.0.
    public static let entry = "selancar"
    /// The command for a terminal before 0.2.0, and its script inside the app.
    public static let command = "selancar"
    /// Who made something of ours, in the lists of the Gallery, in themes and in skills.
    static let maker = "Selancar"
    /// Of our own pages, such as "selancar:settings". Bookmarks, history and the tabs of the last time have it.
    public static let scheme = "selancar"
    /// What a site may put into its rules for robots.
    static let robot = "selancar"

    /// Endings of files that people have.
    public static let themeFile = "selancartheme", actionFile = "selancaraction"
    /// The first line of such an action file.
    static let actionLine = "Selancar App action"
    /// Before the names of the themes that come with the app. The chosen one is saved with it.
    static let themeID = "selancar-"

    /// Labels of entries in the Keychain, as people see them in Keychain Access.
    public static let keyLabel = "Selancar API key", proxyLabel = "Selancar proxy", signInLabel = "Selancar sign-in for AI"

    /// Folders for a moment. Each start removes what one that ended suddenly left there, also one from before the new name.
    public static let commandFolder = "selancar-command-", privateFolder = "selancar-private-", videoFile = "selancar-video-"
}
