import SwiftUI

extension View {
    /// On one line, as wide as there is room. A long one fades out before what stands at the end of its row, without dots.
    /// Only for a title that goes up to a button or a mark: a name between other words keeps its dots, and so does one whose
    /// end matters.
    ///
    /// - Parameter room: What lies over its end, like the cross of a tab.
    func fadesOut(before room: CGFloat = 0) -> some View {
        lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                    Color.clear.frame(width: room)
                }
            }
    }
}
