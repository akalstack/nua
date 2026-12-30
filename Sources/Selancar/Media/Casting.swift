import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// Not in a private window, because the device would hear what is watched, and not past a proxy.
    var canCast: Bool {
        view == .page && !space.proxy.isOn && space.engine.cast != nil && store.activePage?.engine is any CastPage
    }
    func showCastList() {
        guard canCast else { return }
        (store.activePage?.engine as? any CastPage)?.showCastList()
    }
    /// On every tab, because the device goes on when the person looks at another one.
    var showsCasting: Bool { view == .page && !space.castings.isEmpty }
}

/// At the lower edge of the page: where something is cast to, and the end of it.
struct CastingCard: View {
    let shell: ShellModel
    private static let row: CGFloat = 44
    static func size(_ count: Int) -> CGSize { CGSize(width: 340, height: row * CGFloat(count)) }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(shell.space.castings) { casting in
                HStack(spacing: 10) {
                    Sign("tv").foregroundStyle(Theme.accent).accessibilityHidden(true)
                    Text(say("Casting to \(casting.device)")).words(13).foregroundStyle(Theme.ink).fadesOut()
                    Spacer(minLength: 0)
                    Button(say("Stop")) { shell.space.engine.cast?.stopCasting(casting.id) }.buttonStyle(.quiet)
                        .accessibilityLabel(say("Stop casting to \(casting.device)"))
                }
                .padding(.leading, 16).padding(.trailing, 8).frame(height: Self.row)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Google Cast"))
    }
}
