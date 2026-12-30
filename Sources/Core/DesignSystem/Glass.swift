import AppKit
import SwiftUI

public extension View {
    /// The system's Liquid Glass, for what floats above the content.
    func floats(corner: CGFloat) -> some View { modifier(Floating(corner: corner)) }

    /// A bar or box of glass that messages run under. Its far edge slides with the pane.
    func glassBar(corner: CGFloat, line: Theme.Role = .edge, lineShare: CGFloat = 1) -> some View {
        background {
            ZStack {
                GlassPlate(corner: corner)
                SlidingPlate(corner: corner, fill: .solid, fillShare: 0, line: line, lineShare: lineShare, shadow: (0, 0, 0))
            }
        }
    }

    /// An empty part of the window to hold it by: dragging moves it, and a double click fills the
    /// screen or gives the window its size back.
    func windowGrip() -> some View {
        contentShape(.rect).gesture(WindowDragGesture()).simultaneousGesture(TapGesture(count: 2).onEnded { NSApp.currentEvent?.window?.zoom(nil) })
    }
}

private struct Floating: ViewModifier {
    let corner: CGFloat
    @Environment(\.theme) private var theme

    /// With enough of the ground in it for words to be read over a white picture.
    func body(content: Content) -> some View { content.glassEffect(.regular.tint(theme.color(.solid).opacity(0.6)), in: .rounded(corner)) }
}

/// Glass as wide as its place. During a slide the render server stretches it from its old width, so
/// that it is made once.
struct GlassPlate: NSViewRepresentable {
    let corner: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    func makeNSView(context _: Context) -> Plate { Plate() }

    func updateNSView(_ view: Plate, context _: Context) {
        view.glass.cornerRadius = corner
        // Enough of the ground for words to be read whatever runs under it.
        view.glass.tintColor = theme.shade(.solid, isDark: scheme == .dark).color.withAlphaComponent(0.5)
    }

    final class Plate: NSView {
        let glass = NSGlassEffectView()
        private var last: CGFloat = 0

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = false
            addSubview(glass)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            if glass.frame != bounds { glass.frame = bounds }
            let old = last
            last = bounds.width
            guard Slide.isOn, old > 0, last > 0, old != last, let layer else { return }
            let more = old / last - 1
            let width = CABasicAnimation(keyPath: "transform.scale.x")
            (width.fromValue, width.toValue, width.isAdditive) = (more, 0, true)
            Slide.add(width, to: layer)
            // The near edge stays.
            Slide.move(layer, from: layer.anchorPoint.x * last * more)
        }
    }
}
