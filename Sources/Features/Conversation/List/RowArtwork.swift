import AppKit
import DesignSystem

/// The same initials appear beside many messages. Keep a few tiles in this list only.
/// Received pictures always take precedence and are never stored here.
@MainActor
final class RowArtwork {
    private struct Tile: Hashable {
        let top: NSColor
        let bottom: NSColor
        let side: CGFloat
        let initials: String
        let scale: CGFloat
    }

    private struct Symbol: Hashable {
        let name: String
        let height: CGFloat
    }

    private struct Stamp: Hashable {
        let symbol: Symbol
        let role: Theme.Role
        let scale: CGFloat
    }

    private var symbols: [Symbol: NSImage] = [:]
    private var stamps: [Stamp: CGImage] = [:]
    private var tiles: [Tile: CGImage] = [:]
    private var look: Ink?

    private func use(_ ink: Ink) {
        guard look != ink else { return }
        tiles.removeAll()
        stamps.removeAll()
        look = ink
    }

    func drawSymbol(_ name: String, box: CGRect, role: Theme.Role, ink: Ink, scale: CGFloat, in context: CGContext) {
        use(ink)
        let symbol = Symbol(name: name, height: box.height)
        guard let image = image(for: symbol) else { return }
        let place = CGRect(x: box.midX - image.size.width / 2, y: box.midY - image.size.height / 2, width: image.size.width, height: image.size.height)
        // At whole-pixel offsets the same system symbol can reuse its tinted pixels.
        if box.integral == box, box.width == box.height, box.height <= 28, scale == 1 || scale == 2 {
            let key = Stamp(symbol: symbol, role: role, scale: scale)
            let area = place.integral
            if let stamp = stamps[key] { return context.drawUpright(stamp, in: area) }
            if let surface = Self.bitmap(area.size, scale: scale) {
                let previous = NSGraphicsContext.current
                NSGraphicsContext.current = NSGraphicsContext(cgContext: surface, flipped: true)
                Self.paint(image, at: place.offsetBy(dx: -area.minX, dy: -area.minY), color: ink[role], in: surface)
                NSGraphicsContext.current = previous
                if let stamp = surface.makeImage() {
                    if stamps.count >= 12 { stamps.removeAll(keepingCapacity: true) }
                    stamps[key] = stamp
                    return context.drawUpright(stamp, in: area)
                }
            }
        }
        Self.paint(image, at: place, color: ink[role], in: context)
    }

    private func image(for key: Symbol) -> NSImage? {
        if let image = symbols[key] { return image }
        let look = NSImage.SymbolConfiguration(pointSize: key.height * 0.85, weight: .medium).applying(.preferringMonochrome())
        guard let image = NSImage(systemSymbolName: key.name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return nil }
        if symbols.count >= 12 { symbols.removeAll(keepingCapacity: true) }
        symbols[key] = image
        return image
    }

    private static func paint(_ image: NSImage, at place: CGRect, color: CGColor, in context: CGContext) {
        // Drawn in black and then coloured, so that open shapes stay open.
        context.saveGState()
        context.beginTransparencyLayer(in: place, auxiliaryInfo: nil)
        image.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        context.setBlendMode(.sourceIn)
        context.setFillColor(color)
        context.fill(place)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private static func bitmap(_ size: CGSize, scale: CGFloat) -> CGContext? {
        let (width, height) = (Int(size.width * scale), Int(size.height * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        return context
    }

    func tile(id: String, initials: String, box: CGRect, scale: CGFloat, ink: Ink) -> CGImage? {
        // The large tiles lie on whole pixels. Draw small, overlapping faces in place.
        guard box.width > 30, box.width <= 40, box.height == box.width, box.integral == box,
              scale == 1 || scale == 2, initials.utf8.count <= 32 else { return nil }
        use(ink)
        let (top, bottom) = FaceColors.of(id)
        let key = Tile(top: top, bottom: bottom, side: box.width, initials: initials, scale: scale)
        if let image = tiles[key] { return image }
        guard let context = Self.bitmap(box.size, scale: scale) else { return nil }
        let area = CGRect(origin: .zero, size: box.size)
        context.addPath(CGPath(roundedRect: area, cornerWidth: 10, cornerHeight: 10, transform: nil))
        context.clip()
        Self.draw(id: id, initials: initials, box: area, ink: ink, in: context)
        guard let image = context.makeImage() else { return nil }
        if tiles.count >= 12 { tiles.removeAll(keepingCapacity: true) }
        tiles[key] = image
        return image
    }

    static func draw(id: String, initials: String, box: CGRect, ink: Ink, in context: CGContext) {
        let (top, bottom) = FaceColors.of(id)
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: box.origin, end: CGPoint(x: box.maxX, y: box.maxY), options: [])
        }
        let letters = NSAttributedString(string: initials, attributes: [
            .font: Letters.font(size: box.width * 0.37, weight: .bold), NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink[.onFill]
        ])
        let text = TextBox(letters, width: 100, lineHeight: box.height, mostLines: 1)
        text.draw(at: CGPoint(x: box.midX - text.size.width / 2, y: box.minY), in: context) { _ in nil }
    }
}
