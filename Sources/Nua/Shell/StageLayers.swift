import AppKit

/// What lies on what in the window, from the bottom to the top. Every view on the stage is put on one of these by its name.
/// So the order is written down once, and nobody has to know who else is there at that moment.
///
/// What is on top at a point gets the click, the hover, the shape of the pointer and what is dropped there, because all of
/// them ask `StageView.hitTest`. What is not shown gets nothing, and not the keyboard either, see `BrowserWindow`.
enum StageLayer: Int, Comparable, CaseIterable {
    /// The ground, and pages nobody sees.
    case frame
    case bars
    case page
    /// A look at a link.
    case look
    case panel
    case start
    case input
    /// A message on its way from the input.
    case flight
    case picture
    case panelEdge
    /// The button of AI. A sidebar that slides out covers it.
    case barButton
    case sidebar
    /// What stands on the sidebar, or above it beside the window buttons.
    case strip
    /// A diagram or a test of a site that covers the page.
    case cover
    /// Lists, the panel of a site and what Selancar says.
    case card
    case command
    /// What the hand holds.
    case held
    case glance
    case side
    case label

    static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }
}

/// Which layer a view of the stage is on.
struct StageLayers {
    private let known = NSMapTable<NSView, NSNumber>.weakToStrongObjects()

    subscript(view: NSView) -> StageLayer? {
        get { known.object(forKey: view).flatMap { StageLayer(rawValue: $0.intValue) } }
        nonmutating set { known.setObject(newValue.map { NSNumber(value: $0.rawValue) }, forKey: view) }
    }
}

extension StageView {
    /// On top of its layer, below all higher ones.
    /// - Parameter other: One of the same layer that stays above it.
    func place(_ view: NSView, on layer: StageLayer, under other: NSView? = nil) {
        layers[view] = layer
        if let other, other.superview === self { return addSubview(view, positioned: .below, relativeTo: other) }
        let next = subviews.first { $0 !== view && (layers[$0] ?? .label) > layer }
        if let next { addSubview(view, positioned: .below, relativeTo: next) } else { addSubview(view) }
    }

    /// What is on top there, or nil when that is only the frame of the window.
    /// - Parameter point: On the stage.
    func layer(at point: CGPoint) -> StageLayer? {
        guard var top = hitTest(superview.map { convert(point, to: $0) } ?? point), top !== self else { return nil }
        while let above = top.superview, above !== self { top = above }
        return layers[top]
    }
}
