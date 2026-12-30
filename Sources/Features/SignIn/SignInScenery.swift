import AppKit
import DesignSystem
import SwiftUI

/// Pieces of a chat, going round behind the form.
struct SignInScenery: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SceneryView { SceneryView() }
    func updateNSView(_ view: SceneryView, context: Context) { view.isStill = reduceMotion }
}

/// Moved by Core Animation alone: once the ways are set, the app itself does nothing. They stand
/// still while the window cannot be seen, and are gone with the form.
final class SceneryView: NSView {
    private struct Thing {
        let piece: SceneryPiece
        let ring: Int
        /// Where on its ring it starts, as a share of the way round.
        let start: Double
    }

    private static let things = [
        Thing(piece: .message, ring: 0, start: 0.429), Thing(piece: .bell, ring: 0, start: 0.571), Thing(piece: .code, ring: 0, start: 0.714), Thing(piece: .reactions, ring: 0, start: 0.857),
        Thing(piece: .reply, ring: 0, start: 0), Thing(piece: .file, ring: 0, start: 0.143), Thing(piece: .channel, ring: 0, start: 0.286), Thing(piece: .photo, ring: 1, start: 0.083),
        Thing(piece: .sent, ring: 1, start: 0.417), Thing(piece: .sound, ring: 1, start: 0.583), Thing(piece: .mention, ring: 1, start: 0.917), Thing(piece: .lock, ring: 1, start: 0.75), Thing(piece: .typing, ring: 1, start: 0.25)
    ]
    /// How long once round takes, and which way it goes.
    private static let rings: [(seconds: Double, clockwise: Bool)] = [(80, true), (130, false)]

    // The layers stretch the ground and repeat the grid. Drawn by a view, either would take the
    // memory of a whole window, several times over.
    /// Darkest in the middle, where the words are.
    private static let night = SoftLight.picture(ground: NSColor(srgbRed: 0.035, green: 0.045, blue: 0.11, alpha: 1), lights: [
        (NSColor(srgbRed: 0.12, green: 0.27, blue: 0.7, alpha: 1), CGPoint(x: 0, y: 0), 0.6), (NSColor(srgbRed: 0.34, green: 0.2, blue: 0.68, alpha: 1), CGPoint(x: 1, y: 0.9), 0.58),
        (NSColor(srgbRed: 0.05, green: 0.34, blue: 0.48, alpha: 1), CGPoint(x: 0, y: 1), 0.42)
    ])

    /// A grid.
    private let points = {
        let points = CALayer()
        points.backgroundColor = NSColor(patternImage: NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor(srgbRed: 0.6, green: 0.78, blue: 1, alpha: 0.2).setFill()
            NSBezierPath(ovalIn: NSRect(x: 9, y: 9, width: 1.7, height: 1.7)).fill()
            return true
        }).cgColor
        return points
    }()
    private let lines = [CAShapeLayer(), CAShapeLayer()]
    private let layers = things.map { _ in CALayer() }
    private let began = CACurrentMediaTime()
    private var laidOut = CGSize.zero
    private var watch: NSObjectProtocol?
    var isStill = false { didSet { if isStill != oldValue { laidOut = .zero; needsLayout = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
        layer?.contents = Self.night
        layer?.contentsGravity = .resize
        layer?.addSublayer(points)
        for line in lines {
            line.fillColor = nil
            line.strokeColor = CGColor(srgbRed: 0.55, green: 0.7, blue: 1, alpha: 0.13)
            line.lineWidth = 1
            line.lineDashPattern = [1, 7]
            line.lineCap = .round
            layer?.addSublayer(line)
        }
        for thing in layers.reversed() {
            thing.contentsGravity = .resizeAspect
            layer?.addSublayer(thing)
        }
        for (thing, layer) in zip(Self.things, layers) { layer.contents = thing.piece.picture }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not in a storyboard") }

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rest() }
            }
        }
        rest()
    }

    override func layout() {
        super.layout()
        guard bounds.size != laidOut, bounds.width > 0 else { return }
        laidOut = bounds.size
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let ways = [(max(300, bounds.width * 0.36), max(250, bounds.height * 0.385)), (bounds.width * 0.53, bounds.height * 0.56)]
            .map { CGRect(x: middle.x - $0.0, y: middle.y - $0.1, width: $0.0 * 2, height: $0.1 * 2) }
        // Things keep their size against the window, so that a small one is not full of them.
        let scale = min(1.15, max(0.68, bounds.height / 800))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        points.frame = bounds
        for (line, way) in zip(lines, ways) { line.path = CGPath(ellipseIn: way, transform: nil) }
        for (thing, layer) in zip(Self.things, layers) {
            layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(layer.contentsWide) * scale, height: CGFloat(layer.contentsHigh) * scale)
            layer.opacity = thing.ring == 0 ? 1 : 0.7
            place(layer, thing, on: ways[thing.ring])
        }
        CATransaction.commit()
    }

    private func place(_ layer: CALayer, _ thing: Thing, on way: CGRect) {
        layer.removeAnimation(forKey: "round")
        layer.removeAnimation(forKey: "sway")
        let angle = thing.start * 2 * .pi
        layer.position = CGPoint(x: way.midX + cos(angle) * way.width / 2, y: way.midY + sin(angle) * way.height / 2)
        guard !isStill else { return }
        let ring = Self.rings[thing.ring], path = CGMutablePath()
        // An ellipse that begins where the thing stands, so that a still picture and a moving one agree.
        path.addArc(center: .zero, radius: 1, startAngle: angle, endAngle: angle + (ring.clockwise ? -2 : 2) * .pi, clockwise: ring.clockwise,
                    transform: CGAffineTransform(translationX: way.midX, y: way.midY).scaledBy(x: way.width / 2, y: way.height / 2))
        let round = CAKeyframeAnimation(keyPath: "position")
        (round.path, round.calculationMode, round.duration, round.repeatCount) = (path, .paced, ring.seconds, .infinity)
        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        (sway.fromValue, sway.toValue, sway.duration, sway.autoreverses, sway.repeatCount) = (-0.06, 0.06, 5 + thing.start * 3, true, .infinity)
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        for (animation, key) in [(round, "round"), (sway, "sway")] {
            // One beginning for all of them: resizing the window does not send anything back to its start.
            animation.beginTime = self.layer?.convertTime(began, from: nil) ?? began
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
            layer.add(animation, forKey: key)
        }
    }

    private func rest() {
        guard let layer else { return }
        let isSeen = window?.occlusionState.contains(.visible) == true
        guard isSeen == (layer.speed == 0) || !isSeen else { return }
        if isSeen {
            let stopped = layer.timeOffset
            (layer.speed, layer.timeOffset, layer.beginTime) = (1, 0, 0)
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - stopped
        } else if layer.speed != 0 {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            (layer.speed, layer.timeOffset) = (0, now)
        }
    }

}

private extension CALayer {
    /// The size its picture was drawn for.
    var contentsWide: Int { contents.map { ($0 as! CGImage).width / 2 } ?? 0 }
    var contentsHigh: Int { contents.map { ($0 as! CGImage).height / 2 } ?? 0 }
}
