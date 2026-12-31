/// The browser was called Selancar until 0.1.2. Lists and files still say so where they name who made something: versions
/// from before the new name read them too, and would take a theme of ours for one of somebody else.
public enum OurName {
    public static let shown = "Nua"
    static let inFiles = OldName.maker

    public static func isOurs(_ maker: String) -> Bool { maker == inFiles || maker == shown }
    /// Who made something, as the person reads it.
    public static func shown(_ maker: String) -> String { isOurs(maker) ? shown : maker }
}
