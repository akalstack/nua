import AppKit
import SwiftUI

/// A card over the page, as a sheet of its window. It is always as high as what it shows, also when that changes, and never
/// higher than the window it hangs on. More than that scrolls in the card.
///
/// macOS alone would open it as low as its content can get. A list that scrolls can get as low as nothing, and the window
/// would then stay that low.
final class CardWindow: NSWindow {
    /// In a very low window it hangs over the edge instead, so a few rows of a list can always be seen.
    static let least: CGFloat = 360
    /// Between its lower edge and the one of the window.
    private static let gap: CGFloat = 16

    private weak var under: NSWindow?
    private let motion: MotionSettings
    /// How high its content would like to be.
    private var wanted: CGFloat = 0
    /// Where it is going, or is.
    private var goal: CGFloat = 0
    /// Where it is on its way. A window only has whole points, so small steps would be lost there.
    private var now: CGFloat = 0
    private var speed: CGFloat = 0
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    /// It is as high as it wants to be, and does not move.
    var isAtRest: Bool { link == nil && frame.height == goal }

    init(over window: NSWindow, motion: MotionSettings, ground: NSColor, _ view: some View) {
        (under, self.motion) = (window, motion)
        super.init(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        appearance = window.appearance
        backgroundColor = ground
        let host = NSHostingController(
            rootView: Measured { [weak self] height in
                // Not in the middle of laying it out.
                DispatchQueue.main.async { self?.follow(height) }
            } content: {
                view
            })
        // Its size is decided here. macOS would only keep it between the least and the most.
        host.sizingOptions = []
        host.safeAreaRegions = []
        contentViewController = host
        let size = host.sizeThatFits(in: CGSize(width: CGFloat.infinity, height: .infinity))
        wanted = size.height
        goal = room(for: wanted)
        setContentSize(CGSize(width: size.width, height: goal))
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBelowChanged), name: NSWindow.didResizeNotification, object: window)
    }

    private func room(for height: CGFloat) -> CGFloat {
        guard let under else { return height.rounded(.up) }
        return min(height, max(Self.least, under.contentLayoutRect.height - Self.gap)).rounded(.up)
    }

    private func follow(_ height: CGFloat) {
        wanted = height
        go(moves: true)
    }

    @objc private func windowBelowChanged() { go(moves: false) }

    private func go(moves: Bool) {
        let next = room(for: wanted)
        guard next != goal else { return }
        goal = next
        guard moves, isVisible, motion.effects != .reduced else { return arrive() }
        // One that is on its way only gets another goal, and keeps its speed.
        guard link == nil else { return }
        now = frame.height
        let link = displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func arrive() {
        link?.invalidate()
        (link, last, speed) = (nil, nil, 0)
        set(goal)
    }

    /// The upper edge stays.
    private func set(_ height: CGFloat) {
        guard height != frame.height else { return }
        setFrame(CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard isVisible, let spring = motion.layerSpring(.setupStep) else { return arrive() }
        // Small steps, so it is the same movement on a slow display and after a moment without pictures.
        var left = min(link.targetTimestamp - (last ?? link.timestamp), 0.1)
        last = link.targetTimestamp
        while left > 0 {
            let part = min(left, 1 / 240.0)
            left -= part
            speed += ((goal - now) * spring.stiffness - speed * spring.damping) * part
            now += speed * part
        }
        if abs(now - goal) < 0.5, abs(speed) < 12 { arrive() } else { set(now.rounded()) }
    }
}

/// Fills the window, and says how high its content would be with all the room it wants.
private struct Measured<Content: View>: View {
    let tell: (CGFloat) -> Void
    @ViewBuilder let content: Content

    var body: some View { Measure(tell: tell) { content } }

    private struct Measure: Layout {
        let tell: (CGFloat) -> Void

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let view = subviews.first else { return .zero }
            let wanted = view.sizeThatFits(ProposedViewSize(width: nil, height: nil))
            guard let height = proposal.height, height.isFinite else { return wanted }
            return CGSize(width: wanted.width, height: height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            guard let view = subviews.first else { return }
            tell(view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height)
            view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// What every card over the page has: a title, a line about it, what it is about, and the buttons. In a card that is still
/// growing or closing the buttons stay at its lower edge.
struct CardOverPage<Content: View, Buttons: View>: View {
    let title: String
    let detail: String
    let width: CGFloat
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).words(17, .semibold).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(detail).words(13).foregroundStyle(Theme.quiet).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, 14)
            // Before the empty room below it.
            content.layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 8) { buttons }.padding(.top, 16)
        }
        .padding(22)
        .frame(width: width)
        .background(Theme.surface)
        .buttonStyle(.quiet).tint(Theme.accent)
    }
}
