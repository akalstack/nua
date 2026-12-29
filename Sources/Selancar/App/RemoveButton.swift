import SwiftUI

/// Takes something small out of a list of Settings, with Undo.
struct RemoveButton: View {
    let name: String
    /// What VoiceOver says when it is not "Remove" and the name.
    var label: String?
    /// - Returns: How it comes back.
    let remove: () -> (() -> Void)?
    /// Settings are a tab of its window, where the line with Undo is.
    @Environment(ShellModel.self) private var shell: ShellModel?

    var body: some View {
        Button(say("Remove")) { if let undo = remove() { shell?.offerUndo(say("Removed \(name)"), undo: undo) } }
            .accessibilityLabel(label ?? say("Remove \(name)"))
    }
}

/// Something that cannot come back is asked about first, and then there is no Undo.
struct AskingButton: View {
    let title: String
    let question: String
    let words: String
    var label: String?
    let run: () -> Void
    @State private var isAsking = false

    var body: some View {
        Button(title) { isAsking = true }.accessibilityLabel(label ?? title)
            .confirmationDialog(question, isPresented: $isAsking) {
                Button(title, role: .destructive, action: run)
            } message: {
                Text(words)
            }
    }
}
