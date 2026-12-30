import AppKit
import ChatBridge
import QuickLookThumbnailing

public extension FileRow {
    /// Under this a file is fetched to show what is in it, without a click.
    static let largestPreview: Int64 = 32 << 20

    /// By this `Pictures` knows a still of a film or the first page of a document; `nil` for what
    /// has none, or is too large to be fetched unasked.
    var previewID: String? {
        guard [.film, .pages, .words].contains(kind), size <= Self.largestPreview else { return nil }
        // A name has no slash, so the id can be told from it again.
        return "\(kind == .words ? "words" : "preview"):\(name)/\(id)"
    }

    /// The file itself while it is only on this Mac.
    var localPath: URL? { id.hasPrefix("local:") ? URL(filePath: String(id.dropFirst(6))) : nil }
}

/// Makes pictures of files: of those on this Mac that are being sent, and stills and first pages.
/// A few at a time, the newest wish first, since that is what the person looks at.
@MainActor
final class FilePreviews {
    private let files: FetchedFiles
    private let done: (Pictures.Decoded) -> Void
    private var waiting: [String] = []
    private var running = 0

    init(files: FetchedFiles, done: @escaping (Pictures.Decoded) -> Void) { (self.files, self.done) = (files, done) }

    static func makes(_ id: String) -> Bool { ["local:", "preview:", "words:"].contains(where: id.hasPrefix) }

    func make(_ id: String) {
        waiting.append(id)
        next()
    }

    private func next() {
        while running < 3, let id = waiting.popLast() {
            running += 1
            Task {
                let image = await image(for: id)
                done(.init(id, image))
                running -= 1
                next()
            }
        }
    }

    private func image(for id: String) async -> CGImage? {
        if id.hasPrefix("local:") {
            let file = URL(filePath: String(id.dropFirst(6)))
            return await Task.detached(priority: .userInitiated) { Pictures.Decoded.small(CGImageSourceCreateWithURL(file as CFURL, nil), side: Pictures.side) }.value
        }
        let isWords = id.hasPrefix("words:")
        let parts = id.dropFirst(isWords ? 6 : 8).split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let row = FileRow(id: parts[1], name: parts[0], size: 0, kind: .other, width: 0, height: 0)
        guard let file = try? await files.fetch(row) else { return nil }
        if isWords { return await Task.detached(priority: .userInitiated) { FirstLines.picture(of: file) }.value }
        return await Self.firstPage(of: file)
    }

    static func firstPage(of file: URL) async -> CGImage? {
        // macOS makes a sheet as wide as a page, and one of many columns is a grey line then. So it
        // is drawn large, and only the corner where people begin to read is kept.
        let isSheet = ["xls", "xlsx"].contains(file.pathExtension.lowercased())
        let side: CGFloat = isSheet ? 1000 : 360
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: side, height: side), scale: 2, representationTypes: .thumbnail)
        guard let page = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage else { return nil }
        return isSheet ? await Task.detached(priority: .userInitiated) { corner(of: page) }.value : page
    }

    /// How far down something is written, among the first `most` rows of pixels.
    private nonisolated static func lastInk(of page: CGImage, most: Int) -> Int {
        let wide = min(page.width, 760), high = min(page.height, most)
        guard let part = page.cropping(to: CGRect(x: 0, y: 0, width: wide, height: high)),
              let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return most }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: wide, height: high))
        context.draw(part, in: CGRect(x: 0, y: 0, width: wide, height: high))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return most }
        return ((0..<high).last { row in (0..<wide).contains { bytes[row * wide + $0] < 200 } } ?? most - 1) + 1
    }

    /// Copied, so that the large picture does not stay in memory behind the small one.
    private nonisolated static func corner(of page: CGImage) -> CGImage? {
        // A few rows alone would leave the rest white, as if nothing were in it, so those are shown larger.
        let used = lastInk(of: page, most: 475) + 24
        let width = min(page.width, max(380, min(760, used * 8 / 5))), height = min(page.height, width * 5 / 8)
        guard let part = page.cropping(to: CGRect(x: 0, y: 0, width: width, height: height)), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let all = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(all)
        context.draw(part, in: all)
        return context.makeImage()
    }
}
