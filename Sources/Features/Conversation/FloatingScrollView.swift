import AppKit

/// Its bar lies over what it scrolls. macOS sets the style again for a mouse and for "Show scroll
/// bars: Always", and that bar takes room of its own: what is laid out for the full width was cut then.
final class FloatingScrollView: NSScrollView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        scrollerStyle = .overlay
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}
