import CoreGraphics
import Foundation
import ImageIO
import Observation

/// The faces and pictures on screen, decoded off the main actor and asked for once.
@MainActor @Observable
public final class Pictures {
    public private(set) var faces: [String: CGImage] = [:]
    public private(set) var emoji: [String: CGImage] = [:]
    /// The list draws by itself, so it is told which people, emoji or files are new.
    @ObservationIgnored public var watchers: [ObjectIdentifier: (Set<String>) -> Void] = [:]
    @ObservationIgnored private let images = NSCache<NSString, CGImage>()
    @ObservationIgnored private var missing: Set<String> = []
    /// Tiles of files.
    @ObservationIgnored public private(set) lazy var small = SmallPictures { [weak self] in await self?.whole($0) }
    /// Who waits for one to make a small one of it.
    @ObservationIgnored private var waiting: [String: [CheckedContinuation<CGImage?, Never>]] = [:]
    /// What was asked for and is not here.
    @ObservationIgnored private var asked: [String: Kind] = [:]
    @ObservationIgnored var ask: (Kind, String) -> Void = { _, _ in }

    enum Kind { case face, emoji, image }

    /// Twice the points of the largest picture in a message.
    nonisolated static let side = 860
    /// Enough for a tile of a file, which shows a part of it.
    nonisolated static let tileSide = 600
    /// Those that only a tile waits for, so that no more is read of them than it needs.
    nonisolated let forTiles = LockedValue<Set<String>>([])

    init() { images.totalCostLimit = 12 << 20 }

    public func face(_ id: String) -> CGImage? {
        if let face = faces[id] { return face }
        request(.face, id)
        return nil
    }

    public func emoji(_ id: String) -> CGImage? {
        if let picture = emoji[id] { return picture }
        request(.emoji, id)
        return nil
    }

    public func image(_ id: String) -> CGImage? {
        if let image = images.object(forKey: id as NSString) { return image }
        if !missing.contains(id) { request(.image, id) }
        return nil
    }

    /// It was asked for, and neither it nor a refusal has come.
    public func isOnItsWay(_ id: String) -> Bool { asked[id] == .image }

    /// Once, and it is not kept here: whoever asks makes something smaller of it.
    private func whole(_ id: String) async -> CGImage? {
        if let picture = images.object(forKey: id as NSString) { return picture }
        guard !missing.contains(id) else { return nil }
        return await withCheckedContinuation {
            waiting[id, default: []].append($0)
            if asked[id] == nil { forTiles.with { _ = $0.insert(id) } }
            request(.image, id)
        }
    }

    /// Asks after this turn of the run loop: a view that is being drawn must not change anything.
    private func request(_ kind: Kind, _ id: String) {
        guard !id.isEmpty, asked[id] == nil else { return }
        asked[id] = kind
        let ask = ask
        DispatchQueue.main.async { ask(kind, id) }
    }

    /// The old one is shown until the new one is here.
    func renewFace(_ id: String) {
        if faces[id] != nil { request(.face, id) }
    }

    /// Files from this Mac are on the server, by their new ids. What was shown of them stays.
    func adopt(_ files: [String: String]) {
        for (new, old) in files {
            if let image = images.object(forKey: old as NSString) { images.setObject(image, forKey: new as NSString, cost: image.bytesPerRow * image.height) }
        }
    }

    /// Nobody looks at a page of files any more.
    public func leaveFiles() {
        small.forget()
        SpareMemory.giveBack()
    }

    /// Forgets the large ones. What is on the screen stays there.
    public func rest() {
        images.removeAllObjects()
        leaveFiles()
    }

    /// There is a connection again, so what did not come may come now.
    func askAgain() {
        let waiting = asked
        asked = [:]
        let gone = missing
        missing = []
        for (id, kind) in waiting where kind != .image { request(kind, id) }
        // Nobody else would ask for these again.
        for id in self.waiting.keys { request(.image, id) }
        let fresh = gone.union(waiting.keys)
        if !fresh.isEmpty { watchers.values.forEach { $0(fresh) } }
    }

    /// Whether somebody waited for it.
    @discardableResult private func answer(_ picture: Decoded) -> Bool {
        guard let who = waiting.removeValue(forKey: picture.id) else { return false }
        who.forEach { $0.resume(returning: picture.image) }
        return true
    }

    func take(_ news: [Decoded]) {
        var fresh = Set<String>()
        for picture in news {
            fresh.insert(picture.id)
            asked[picture.id] = nil
            switch (picture.kind, picture.image) {
            case (.face, let image?): faces[picture.id] = image
            case (.emoji, let image?): emoji[picture.id] = image
            case (.image, let image?):
                SpareMemory.giveBack()
                if answer(picture) { continue }
                images.setObject(image, forKey: picture.id as NSString, cost: image.bytesPerRow * image.height)
            case (.image, nil):
                missing.insert(picture.id)
                answer(picture)
            default: break
            }
        }
        if !fresh.isEmpty { watchers.values.forEach { $0(fresh) } }
    }

    struct Decoded: Sendable {
        let kind: Kind
        let id: String
        let image: CGImage?

        /// Reads only as many pixels as are shown. Runs on the core's thread.
        init(_ kind: Kind, _ id: String, bytes: Data?, side: Int = Pictures.side) {
            (self.kind, self.id) = (kind, id)
            image = Self.small(bytes.flatMap { CGImageSourceCreateWithData($0 as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) }, side: kind == .image ? side : 96)
        }

        init(_ id: String, _ image: CGImage?) { (kind, self.id, self.image) = (.image, id, image) }

        static func small(_ source: CGImageSource?, side: Int) -> CGImage? {
            source.flatMap {
                CGImageSourceCreateThumbnailAtIndex($0, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side
                ] as CFDictionary)
            }
        }
    }
}
