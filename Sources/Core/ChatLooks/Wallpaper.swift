import AppKit
import DesignSystem
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// What is behind the bubbles of a chat.
public enum Wallpaper: String, CaseIterable, Identifiable, Sendable {
    case doodles, dots, plain, picture

    public var id: String { rawValue }
    public var title: String { self == .picture ? "Your picture" : rawValue.capitalized }

    private static let file = URL.applicationSupportDirectory.appending(path: "Matter Moka/wallpaper.jpg")

    /// Keeps a copy only as large as a window needs. `false` when it is no picture.
    @concurrent public static func keep(_ picture: URL) async -> Bool {
        let isOpen = picture.startAccessingSecurityScopedResource()
        defer { if isOpen { picture.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil), let image = small(source) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target)
    }

    @concurrent static func kept() async -> CGImage? { CGImageSourceCreateWithURL(file as CFURL, nil).flatMap(small) }

    private static func small(_ source: CGImageSource) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1600
        ] as CFDictionary)
    }
}

/// Fills its place with the wallpaper. A pattern is one small tile that the render server repeats.
public struct ChatWallpaper: View {
    private let wallpaper: Wallpaper
    @AppStorage(Preferences.wallpaperPicture) private var pictures = 0
    @State private var picture: CGImage?
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    public init(_ wallpaper: Wallpaper) { self.wallpaper = wallpaper }

    public var body: some View {
        ZStack {
            switch wallpaper {
            case .plain: Color.clear
            case .doodles, .dots:
                Tiles(wallpaper: wallpaper, color: theme.shade(.text, isDark: scheme == .dark).color.withAlphaComponent(wallpaper == .dots ? 0.13 : 0.075))
            case .picture:
                if let picture {
                    Color.clear.overlay { Image(decorative: picture, scale: 2).resizable().scaledToFill() }.clipped()
                    // Names and times between the bubbles stay readable.
                    theme.color(.ground).opacity(0.35)
                }
            }
        }
        .task(id: wallpaper == .picture ? pictures : -1) { picture = wallpaper == .picture ? await Wallpaper.kept() : nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct Tiles: NSViewRepresentable {
    let wallpaper: Wallpaper
    let color: NSColor

    func makeNSView(context _: Context) -> TileView { TileView() }
    func updateNSView(_ view: TileView, context _: Context) { view.show(wallpaper, color) }
}

private final class TileView: NSView {
    private let tile = CALayer(), line = CAReplicatorLayer(), all = CAReplicatorLayer()
    private var shown: (Wallpaper, NSColor)?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        tile.contentsScale = 2
        line.addSublayer(tile)
        all.addSublayer(line)
        layer?.addSublayer(all)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func show(_ wallpaper: Wallpaper, _ color: NSColor) {
        guard shown?.0 != wallpaper || shown?.1 != color else { return }
        shown = (wallpaper, color)
        let side: CGFloat = wallpaper == .dots ? 22 : Doodles.side
        tile.frame = CGRect(x: 0, y: 0, width: side, height: side)
        tile.contents = wallpaper == .dots ? Doodles.dot(side, color) : Doodles.tile(color)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let side = max(1, tile.frame.width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.instanceCount = Int((bounds.width / side).rounded(.up))
        line.instanceTransform = CATransform3DMakeTranslation(side, 0, 0)
        all.instanceCount = Int((bounds.height / side).rounded(.up))
        all.instanceTransform = CATransform3DMakeTranslation(0, side, 0)
        CATransaction.commit()
    }
}

/// Small things from a day of talking, scattered over a tile whose edges meet.
@MainActor
private enum Doodles {
    static let side: CGFloat = 336
    private static let cells = 8
    private static let signs = [
        "cup.and.saucer", "heart", "paperplane", "camera", "moon.stars", "bicycle", "leaf", "music.note", "gift", "book", "cloud.sun", "pawprint",
        "headphones", "key", "lightbulb", "airplane", "star", "fork.knife", "gamecontroller", "umbrella", "bell", "map", "birthday.cake", "paintbrush",
        "sailboat", "guitars", "alarm", "puzzlepiece", "flame", "fish", "tshirt", "balloon", "bolt", "scissors", "globe", "carrot",
        "bubble.left", "face.smiling", "trophy", "tram", "ladybug", "crown", "drop", "mountain.2", "wand.and.stars", "tent", "film", "hare",
        "snowflake", "pencil", "eyeglasses", "house", "basketball", "tortoise", "popcorn", "sun.max", "bird", "binoculars", "tree", "hand.thumbsup",
        "die.face.5", "backpack", "camera.macro", "sparkles"
    ]

    static func tile(_ color: NSColor) -> CGImage? {
        paint(side) {
            let cell = side / CGFloat(cells)
            var seed: UInt64 = 20_261
            func chance(_ range: ClosedRange<CGFloat>) -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return range.lowerBound + CGFloat(seed >> 40) / CGFloat(1 << 24) * (range.upperBound - range.lowerBound)
            }
            for index in 0..<cells * cells {
                let size = chance(17...23)
                let look = NSImage.SymbolConfiguration(pointSize: size, weight: .light).applying(.init(paletteColors: [color]))
                guard let sign = NSImage(systemSymbolName: signs[index % signs.count], accessibilityDescription: nil)?.withSymbolConfiguration(look) else { continue }
                // Every other line is moved by half a cell, and what leaves at one side comes in at the other.
                let (column, row) = (index % cells, index / cells)
                let x = (CGFloat(column) + 0.5 + (row.isMultiple(of: 2) ? 0 : 0.5)) * cell + chance(-3...3), y = (CGFloat(row) + 0.5) * cell + chance(-3...3)
                let turn = chance(-0.4...0.4)
                for shift in [0, -side] where x + shift > -cell {
                    NSGraphicsContext.saveGraphicsState()
                    let place = NSAffineTransform()
                    place.translateX(by: x + shift, yBy: y)
                    place.rotate(byRadians: turn)
                    place.concat()
                    sign.draw(in: CGRect(x: -sign.size.width / 2, y: -sign.size.height / 2, width: sign.size.width, height: sign.size.height))
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
        }
    }

    static func dot(_ side: CGFloat, _ color: NSColor) -> CGImage? {
        paint(side) {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: side / 2 - 1.25, y: side / 2 - 1.25, width: 2.5, height: 2.5)).fill()
        }
    }

    private static func paint(_ side: CGFloat, _ draw: () -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(side * 2), height: Int(side * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
