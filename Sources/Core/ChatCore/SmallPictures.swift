import CoreGraphics
import Foundation

/// Pictures cut to the tile they are shown in, for a page of many files. Such a page has more of them
/// than `Pictures` keeps. What was seen stays for scrolling back, and only a few are fetched at
/// once, the last one asked for first, since that is where the person is now.
@MainActor
public final class SmallPictures {
    private static let mostAtOnce = 4
    private let kept = NSCache<NSString, CGImage>()
    private let fetch: (String) async -> CGImage?
    private var running = 0
    private var turns: [CheckedContinuation<Void, Never>] = []

    init(fetch: @escaping (String) async -> CGImage?) {
        self.fetch = fetch
        kept.totalCostLimit = 18 << 20
    }

    /// There at once, or `nil`.
    public func here(_ id: String, _ size: CGSize) -> CGImage? { kept.object(forKey: Self.key(id, size)) }

    /// `size` is in pixels. `nil` when there is no picture, or when nobody waits for it any more.
    public func get(_ id: String, _ size: CGSize, fromTop: Bool) async -> CGImage? {
        if let picture = here(id, size) { return picture }
        if running >= Self.mostAtOnce { await withCheckedContinuation { turns.append($0) } } else { running += 1 }
        defer { if let next = turns.popLast() { next.resume() } else { running -= 1 } }
        // Scrolled past while it waited.
        guard !Task.isCancelled else { return nil }
        guard let whole = await fetch(id) else { return nil }
        guard let picture = await Task.detached(priority: .userInitiated, operation: { Self.cut(whole, to: size, fromTop: fromTop) }).value else { return nil }
        kept.setObject(picture, forKey: Self.key(id, size), cost: picture.bytesPerRow * picture.height)
        return picture
    }

    /// Those on the screen stay there.
    func forget() { kept.removeAllObjects() }

    private static func key(_ id: String, _ size: CGSize) -> NSString { "\(Int(size.width))x\(Int(size.height)) \(id)" as NSString }

    /// Fills `size`, as the tile does, from the middle or from the top.
    private nonisolated static func cut(_ picture: CGImage, to size: CGSize, fromTop: Bool) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let (wide, high) = (CGFloat(picture.width), CGFloat(picture.height)), scale = max(size.width / wide, size.height / high)
        let drawn = CGSize(width: wide * scale, height: high * scale)
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(origin: CGPoint(x: (size.width - drawn.width) / 2, y: fromTop ? size.height - drawn.height : (size.height - drawn.height) / 2), size: drawn))
        return context.makeImage()
    }
}
