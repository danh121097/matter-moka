import QuartzCore
import SwiftUI

/// Panes that slide beside each other. Everything is laid out once for where it ends, and what
/// stood elsewhere before is then moved there by the render server of macOS. The app may be as busy
/// as it likes meanwhile: no frame waits for it.
@MainActor
public enum Slide {
    public static let time = 0.36
    private static var running = 0
    private static var began: CFTimeInterval?
    private static var isTimed = false

    /// Layers move only for what changes in `change`, or because of it.
    public static var isOn: Bool { running > 0 }

    /// `done` is told whether another one has begun meanwhile.
    public static func run(isStill: Bool = false, _ change: () -> Void, done: @escaping (_ isLast: Bool) -> Void = { _ in }) {
        guard !isStill else {
            change()
            return done(true)
        }
        running += 1
        turn += 1
        (began, isTimed) = (nil, false)
        let mine = turn
        change()
        DispatchQueue.main.asyncAfter(deadline: .now() + time + 0.1) {
            running -= 1
            done(mine == turn)
        }
    }

    private static var turn = 0

    /// Moves a layer from where it was, `distance` points to the side of where it is now. Added to
    /// what already moves it, so that turning around in the middle has no jump.
    public static func move(_ layer: CALayer?, from distance: CGFloat) {
        guard isOn, distance != 0, let layer else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        (animation.fromValue, animation.toValue, animation.isAdditive) = (distance, 0, true)
        add(animation, to: layer)
    }

    static func add(_ animation: CABasicAnimation, to layer: CALayer) {
        noteStart()
        animation.duration = time
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        // What was laid out later, such as a long list, joins where the others are by now.
        if let began {
            animation.beginTime = layer.convertTime(began, from: nil)
            animation.fillMode = .backwards
        }
        layer.add(animation, forKey: nil)
    }

    /// All that is laid out in this turn of the run loop starts when the turn reaches the screen.
    private static func noteStart() {
        guard !isTimed else { return }
        isTimed = true
        afterDisplay { began = CACurrentMediaTime() }
    }
}

/// Once Core Animation has committed this turn's drawing, even if an animation continues.
@MainActor
package func afterDisplay(_ action: @escaping @MainActor () -> Void) {
    // Core Animation commits at order two million.
    let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
    let observer = CFRunLoopObserverCreateWithHandler(nil, activities, false, 3_000_000) { _, _ in
        MainActor.assumeIsolated(action)
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
}

/// Holds a part of a pane in a layer of its own, which slides.
public struct Sliding<Content: View>: NSViewRepresentable {
    private let x: CGFloat
    private let offset: CGFloat
    private let isFilling: Bool
    private let content: Content

    /// `x` is where the content is put, in whatever counts for it: when that changes during a slide,
    /// it moves there. `offset` puts it elsewhere itself, such as out of sight.
    public init(x: CGFloat = 0, offset: CGFloat = 0, isFilling: Bool = true, @ViewBuilder content: () -> Content) {
        (self.x, self.offset, self.isFilling, self.content) = (x, offset, isFilling, content())
    }

    /// Only what the app itself hands down. The system's part, such as light or dark, a view of its
    /// own finds out; handed down whole it would undo what is set inside, like a button switched off.
    private func rooted(_ around: EnvironmentValues) -> AnyView {
        AnyView(content.environment(\.theme, around.theme).environment(\.paneWidth, around.paneWidth).environment(\.leadingRoom, around.leadingRoom).disabled(!around.isEnabled))
    }

    public func makeNSView(context: Context) -> SlidingView {
        let view = SlidingView(host: NSHostingView(rootView: rooted(context.environment)))
        (view.x, view.offset) = (x, offset)
        return view
    }

    public func updateNSView(_ view: SlidingView, context: Context) {
        // A pane fills the frame we give it. Only a content-sized control needs
        // the hosting view to measure its minimum, ideal and maximum sizes.
        let sizing: NSHostingSizingOptions = isFilling ? [] : .standardBounds
        if view.host.sizingOptions != sizing { view.host.sizingOptions = sizing }
        view.host.rootView = rooted(context.environment)
        view.move(x: x, offset: offset)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: SlidingView, context _: Context) -> CGSize? {
        isFilling ? proposal.replacingUnspecifiedDimensions() : nsView.host.fittingSize
    }
}

public final class SlidingView: NSView {
    let host: NSHostingView<AnyView>
    var x: CGFloat = 0
    var offset: CGFloat = 0

    init(host: NSHostingView<AnyView>) {
        self.host = host
        super.init(frame: .zero)
        // The window's title bar is not in the way of a part of a pane.
        host.safeAreaRegions = []
        host.wantsLayer = true
        addSubview(host)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override public func layout() {
        super.layout()
        let frame = bounds.offsetBy(dx: offset, dy: 0)
        if host.frame != frame { host.frame = frame }
    }

    func move(x: CGFloat, offset: CGFloat) {
        let distance = self.x + self.offset - x - offset
        (self.x, self.offset) = (x, offset)
        guard distance != 0 else { return }
        needsLayout = true
        Slide.move(host.layer, from: distance)
    }

    /// Out of sight it takes no clicks.
    override public func hitTest(_ point: NSPoint) -> NSView? { offset == 0 ? super.hitTest(point) : nil }
}

/// The ground of a pane or a box, whose far edge slides when it gets wider or narrower.
struct SlidingPlate: NSViewRepresentable {
    let corner: CGFloat
    let fill: Theme.Role
    var fillShare: CGFloat = 1
    let line: Theme.Role
    var lineWidth: CGFloat = 1
    var lineShare: CGFloat = 1
    var shadow: (share: Float, radius: CGFloat, down: CGFloat)
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    func makeNSView(context _: Context) -> Plate { Plate() }

    func updateNSView(_ view: Plate, context _: Context) {
        let ground = theme.shade(fill, isDark: scheme == .dark).color
        guard let layer = view.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = corner
        layer.cornerCurve = .continuous
        layer.backgroundColor = ground.withAlphaComponent(ground.alphaComponent * fillShare).cgColor
        let edge = theme.shade(line, isDark: scheme == .dark).color, border = edge.withAlphaComponent(edge.alphaComponent * lineShare).cgColor
        if layer.borderColor != border {
            let fade = CABasicAnimation(keyPath: "borderColor")
            (fade.fromValue, fade.duration) = (layer.borderColor, 0.2)
            if view.window != nil { layer.add(fade, forKey: "border") }
            layer.borderColor = border
        }
        layer.borderWidth = lineWidth
        layer.shadowColor = .black
        layer.shadowOpacity = shadow.share
        layer.shadowRadius = shadow.radius
        layer.shadowOffset = CGSize(width: 0, height: shadow.down)
        view.corner = corner
        CATransaction.commit()
    }

    final class Plate: NSView {
        var corner: CGFloat = 0
        private var last = CGSize.zero

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            layer?.masksToBounds = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard let layer, bounds.size != last else { return }
            let old = last
            last = bounds.size
            func outline(_ size: CGSize) -> CGPath { CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: min(corner, size.width / 2), cornerHeight: min(corner, size.height / 2), transform: nil) }
            layer.shadowPath = outline(bounds.size)
            guard Slide.isOn, old.width > 0, old.width != bounds.width else { return }
            // The near edge stays, so the anchor goes its share of the way.
            let wider = old.width - bounds.width
            let width = CABasicAnimation(keyPath: "bounds.size.width"), anchor = CABasicAnimation(keyPath: "position.x"), shadow = CABasicAnimation(keyPath: "shadowPath")
            (width.fromValue, width.toValue, width.isAdditive) = (wider, 0, true)
            (anchor.fromValue, anchor.toValue, anchor.isAdditive) = (wider * layer.anchorPoint.x, 0, true)
            shadow.fromValue = outline(CGSize(width: old.width, height: bounds.height))
            [width, anchor, shadow].forEach { Slide.add($0, to: layer) }
        }
    }
}

public extension EnvironmentValues {
    /// How wide the pane is that something stands in, for what keeps to its far side.
    @Entry var paneWidth: CGFloat = 0
    /// A panel stands over everything, so nothing behind it answers the pointer.
    @Entry var isCovered = false
    /// What panes beside the messages take of the window, for what floats over the messages.
    @Entry var besideMessages = EdgeInsets()
}

public extension View {
    /// Keeps to the far side of its pane while that slides.
    func slidesWithFarSide() -> some View { modifier(FarSide()) }
}

private struct FarSide: ViewModifier {
    @Environment(\.paneWidth) private var paneWidth
    func body(content: Content) -> some View { Sliding(x: paneWidth, isFilling: false) { content } }
}
