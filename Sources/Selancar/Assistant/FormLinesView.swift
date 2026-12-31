import SelancarCore
import SwiftUI

/// Several forms, each in a line: its site, what it is about, and how it stands. A line opens to exactly what stands in the
/// form. While a card asks, and afterwards for what became of each.
struct FormLinesView: View {
    let forms: [FormLine]
    let icons: BrowserStore?
    /// Its page, beside the chat.
    let show: (String) -> Void
    @State private var open: String?
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(forms.enumerated()), id: \.element.id) { index, form in
                if index > 0 { Theme.hairline.frame(height: 1) }
                VStack(alignment: .leading, spacing: 0) {
                    line(form)
                    if open == form.id, let draft = form.draft {
                        SendDraftView(draft: draft).padding(.horizontal, 10).padding(.bottom, 12)
                    }
                }
            }
        }
        .background(Rounded(Theme.cardRadius).fill(Theme.field))
        .clipShape(Rounded(Theme.cardRadius))
    }

    private func line(_ form: FormLine) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Button {
                open = open == form.id ? nil : form.id
            } label: {
                HStack(alignment: .top, spacing: 9) {
                    Group {
                        if let icons { SiteIcon(site: form.site, size: 16, store: icons) } else { Sign("globe") }
                    }
                    .frame(width: 16, height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(form.site).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Text(form.summary).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                        HStack(spacing: 4) {
                            mark(form.state).frame(width: 12)
                            Text(form.words).words(12, .medium).fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(color(form.state))
                        if let warning = form.warning {
                            Text(warning).words(12, .medium).foregroundStyle(Theme.warning).fixedSize(
                                horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if form.draft != nil {
                        Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.quiet)
                            .rotationEffect(.degrees(open == form.id ? 90 : 0)).frame(height: 18)
                    }
                }
                .padding(.leading, 10).padding(.vertical, 8).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.985)).disabled(form.draft == nil)
            .accessibilityLabel([form.site, form.summary, form.words, form.warning].compactMap(\.self).joined(separator: ", "))
            .accessibilityValue(form.draft == nil ? "" : open == form.id ? say("Open") : say("Folded"))
            Button(form.canFix ? say("Fix") : say("Show")) { show(form.id) }
                .buttonStyle(.plain).words(12, .medium).foregroundStyle(Theme.accent)
                .padding(.horizontal, 10).frame(minHeight: 34).contentShape(Rectangle())
                .help(form.canFix ? say("Opens the page, so you can fill in the rest") : say("Shows the page"))
                .accessibilityLabel(form.canFix ? say("Fix on \(form.site)") : say("Show \(form.site)"))
        }
    }

    /// Each has a shape of its own, so nobody needs the color.
    @ViewBuilder private func mark(_ state: FormLine.State) -> some View {
        switch state {
        case .ready, .sent: Sign("checkmark").font(.system(size: 9, weight: .bold))
        case .missing, .inHand, .failed: Sign("pencil").font(.system(size: 10, weight: .semibold))
        case .asksAlone, .unclear: Sign("questionmark").font(.system(size: 10, weight: .bold))
        case .sending: AgentMarkView(mark: .working, size: 11)
        case .notSent: Sign("xmark").font(.system(size: 9, weight: .bold))
        }
    }

    private func color(_ state: FormLine.State) -> AnyShapeStyle {
        switch state {
        case .ready, .sent, .sending: AnyShapeStyle(Theme.accent)
        case .unclear: AnyShapeStyle(Theme.warning)
        default: AnyShapeStyle(Theme.quiet)
        }
    }
}

/// What became of them. It stays in the chat, without what stood in them.
struct SentFormsView: View {
    let forms: [FormLine]
    let icons: BrowserStore?
    let show: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(FormLine.outcome(forms)).words(13, .semibold).foregroundStyle(Theme.ink)
            FormLinesView(forms: forms, icons: icons, show: show)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityLabel(FormLine.outcome(forms))
    }
}
