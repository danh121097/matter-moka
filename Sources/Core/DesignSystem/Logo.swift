import AppKit
import SwiftUI

/// The app's sign inside the app: its icon, without the margin that macOS leaves around one.
public struct Logo: View {
    /// How much of the picture the icon itself takes.
    private static let share: CGFloat = 824 / 1024
    private let size: CGFloat

    public init(size: CGFloat) { self.size = size }

    public var body: some View {
        Image(decorative: Self.picture(size / Self.share), scale: 2).resizable().scaledToFit()
            .frame(width: size / Self.share, height: size / Self.share)
            .frame(width: size, height: size)
    }

    /// Only as large as it is shown: the icon holds one of a thousand points too.
    @MainActor private static func picture(_ side: CGFloat) -> CGImage {
        if let kept = pictures[side] { return kept }
        let pixels = Int(side * 2)
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(named: NSImage.applicationIconName)?.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let picture = context.makeImage()!
        pictures[side] = picture
        return picture
    }

    @MainActor private static var pictures: [CGFloat: CGImage] = [:]
}
