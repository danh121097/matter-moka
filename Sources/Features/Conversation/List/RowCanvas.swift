import AppKit
import IOSurface

/// Memory that is drawn into here and shown by the render server without a copy.
@MainActor
enum RowCanvas {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)
    private static let profile = space?.copyPropertyList()

    /// Four letters as a number: one byte each of blue, green, red and alpha.
    private static let bgra: UInt32 = 0x4247_5241

    /// `place` is the part of the row that is drawn, counted from its top left.
    static func draw(_ place: CGRect, scale: CGFloat, _ paint: (CGContext) -> Void) -> IOSurface? {
        let (width, height) = (Int(place.width * scale), Int(place.height * scale))
        guard width > 0, height > 0, let space,
              let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: bgra]) else { return nil }
        if let profile { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, profile) }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        guard let context = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // From the top left, as the layout counts.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -place.minX, y: -place.minY)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        paint(context)
        NSGraphicsContext.current = before
        return surface
    }
}
