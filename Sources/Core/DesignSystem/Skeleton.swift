import AppKit
import SwiftUI

/// Light that passes over the place of something still on its way. Core Animation moves it. It stops
/// by itself after a while: without a connection nothing comes, and nothing should move for that.
public final class SkeletonLayer: CAGradientLayer {
    private static let turn = 1.5, turns: Float = 20

    public init(frame: CGRect, corner: CGFloat, isDark: Bool) {
        super.init()
        self.frame = frame
        cornerRadius = min(corner, frame.height / 2)
        cornerCurve = .continuous
        masksToBounds = true
        let light = isDark ? CGColor(gray: 1, alpha: 0.13) : CGColor(gray: 1, alpha: 0.75)
        let none = light.copy(alpha: 0) ?? light
        colors = [none, light, none]
        (startPoint, endPoint) = (CGPoint(x: 0, y: 0.35), CGPoint(x: 1, y: 0.65))
        locations = [-0.6, -0.3, 0]
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let pass = CABasicAnimation(keyPath: "locations")
        (pass.fromValue, pass.toValue, pass.duration, pass.repeatCount) = ([-0.6, -0.3, 0], [1, 1.3, 1.6], Self.turn, Self.turns)
        pass.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(pass, forKey: "pass")
    }

    /// Core Animation makes copies to show them.
    override public init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable) public required init?(coder: NSCoder) { nil }
}

/// The same for a view, on a ground of its own.
public struct Skeleton: View {
    private let corner: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    public init(corner: CGFloat = 0) { self.corner = corner }

    public var body: some View {
        theme.color(.raised).overlay { Light(corner: corner, isDark: scheme == .dark) }.clipShape(.rounded(corner)).accessibilityHidden(true)
    }

    private struct Light: NSViewRepresentable {
        let corner: CGFloat
        let isDark: Bool
        func makeNSView(context _: Context) -> Plate { Plate(corner: corner, isDark: isDark) }
        func updateNSView(_: Plate, context _: Context) {}
    }

    private final class Plate: NSView {
        private let corner: CGFloat, isDark: Bool

        init(corner: CGFloat, isDark: Bool) {
            (self.corner, self.isDark) = (corner, isDark)
            super.init(frame: .zero)
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard bounds.width > 0, layer?.sublayers?.first?.frame != bounds else { return }
            layer?.sublayers = [SkeletonLayer(frame: bounds, corner: corner, isDark: isDark)]
        }
    }
}
