import CoreGraphics
import Foundation
import ImageIO
import Observation

/// The faces and pictures on screen, decoded off the main actor and asked for once.
@MainActor
public final class Pictures {
    /// A face arriving should only update views waiting for that person.
    @Observable fileprivate final class Icon { var image: CGImage? }
    private let icons = NSCache<NSString, Icon>()
    private var loading: [String: Icon] = [:]
    /// The list draws by itself, so it is told which people, emoji or files are new.
    public var watchers: [ObjectIdentifier: (Set<String>) -> Void] = [:]
    private let images = NSCache<NSString, CGImage>()
    private var missing: [String: Kind] = [:]
    /// Tiles of files.
    public private(set) lazy var small = SmallPictures(kept: images) { [weak self] in await self?.whole($0) }
    /// Who waits for one to make a small one of it.
    private var waiting: [String: [CheckedContinuation<CGImage?, Never>]] = [:]
    /// What was asked for and is not here.
    private var asked: [String: Kind] = [:]
    private var hasEnded = false
    var ask: (Kind, String) -> Void = { _, _ in }

    enum Kind { case face, emoji, image }

    /// Twice the points of the largest picture in a message.
    nonisolated static let side = 860
    /// Enough for a tile of a file, which shows a part of it.
    nonisolated static let tileSide = 600
    /// Those that only a tile waits for, so that no more is read of them than it needs.
    nonisolated let forTiles = LockedValue<Set<String>>([])

    init() {
        images.totalCostLimit = 18 << 20
        icons.totalCostLimit = 6 << 20
        icons.countLimit = 1024
    }

    public func face(_ id: String) -> CGImage? { icon(.face, id)?.image }
    public func emoji(_ id: String) -> CGImage? { icon(.emoji, id)?.image }

    /// Keep each emoji slot for the life of the visible row. Otherwise a row larger
    /// than the cache would evict and request its own pictures on every redraw.
    public func emojiForRow() -> @MainActor (String) -> CGImage? {
        var visible: [String: Icon] = [:]
        return { [weak self] id in
            // A failed slot may have been evicted before reconnecting.
            if let icon = visible[id], icon.image != nil || self?.missing[id] != nil { return icon.image }
            let icon = self?.icon(.emoji, id)
            visible[id] = icon
            return icon?.image
        }
    }

    private func icon(_ kind: Kind, _ id: String) -> Icon? {
        guard !id.isEmpty, !hasEnded else { return nil }
        if let icon = icons.object(forKey: id as NSString) ?? loading[id] { return icon }
        let icon = Icon()
        loading[id] = icon
        request(kind, id)
        return icon
    }

    public func image(_ id: String) -> CGImage? {
        if let image = images.object(forKey: id as NSString) { return image }
        if missing[id] == nil { request(.image, id) }
        return nil
    }

    /// It was asked for, and neither it nor a refusal has come.
    public func isOnItsWay(_ id: String) -> Bool { asked[id] == .image }

    /// Once, and it is not kept here: whoever asks makes something smaller of it.
    private func whole(_ id: String) async -> CGImage? {
        if let picture = images.object(forKey: id as NSString) { return picture }
        guard missing[id] == nil, !id.isEmpty, !hasEnded else { return nil }
        return await withCheckedContinuation {
            waiting[id, default: []].append($0)
            if asked[id] == nil { forTiles.with { _ = $0.insert(id) } }
            request(.image, id)
        }
    }

    /// Asks after this turn of the run loop: a view that is being drawn must not change anything.
    private func request(_ kind: Kind, _ id: String) {
        guard !hasEnded, !id.isEmpty, asked[id] == nil else { return }
        asked[id] = kind
        let ask = ask
        DispatchQueue.main.async { ask(kind, id) }
    }

    /// The old one is shown until the new one is here.
    func renewFace(_ id: String) {
        if icons.object(forKey: id as NSString) != nil {
            missing[id] = nil
            request(.face, id)
        }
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

    /// What is already on the screen stays there.
    public func rest() {
        icons.removeAllObjects()
        images.removeAllObjects()
        leaveFiles()
    }

    /// No reply can arrive once the session's listener has stopped.
    func end() {
        hasEnded = true
        let pending = waiting
        waiting.removeAll()
        for answers in pending.values { answers.forEach { $0.resume(returning: nil) } }
        loading.removeAll()
        rest()
    }

    /// There is a connection again, so what did not come may come now.
    func askAgain() {
        let waiting = asked
        asked = [:]
        let gone = missing
        missing = [:]
        for (id, kind) in waiting where kind != .image { request(kind, id) }
        for (id, kind) in gone where kind != .image && icons.object(forKey: id as NSString) != nil { request(kind, id) }
        // Nobody else would ask for these again.
        for id in self.waiting.keys { request(.image, id) }
        let fresh = Set(gone.keys).union(waiting.keys)
        if !fresh.isEmpty { watchers.values.forEach { $0(fresh) } }
    }

    /// Whether somebody waited for it.
    @discardableResult private func answer(_ picture: Decoded) -> Bool {
        guard let who = waiting.removeValue(forKey: picture.id) else { return false }
        who.forEach { $0.resume(returning: picture.image) }
        return true
    }

    func take(_ news: [Decoded]) {
        guard !hasEnded else { return }
        var fresh = Set<String>()
        for picture in news {
            fresh.insert(picture.id)
            asked[picture.id] = nil
            switch (picture.kind, picture.image) {
            case (.face, let image), (.emoji, let image):
                let key = picture.id as NSString
                let icon = loading.removeValue(forKey: picture.id) ?? icons.object(forKey: key) ?? Icon()
                if let image { icon.image = image }
                icons.setObject(icon, forKey: key, cost: icon.image.map { $0.bytesPerRow * $0.height } ?? 0)
                missing[picture.id] = image == nil ? picture.kind : nil
            case (.image, let image?):
                SpareMemory.giveBack()
                if answer(picture) { continue }
                images.setObject(image, forKey: picture.id as NSString, cost: image.bytesPerRow * image.height)
            case (.image, nil):
                missing[picture.id] = .image
                answer(picture)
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
