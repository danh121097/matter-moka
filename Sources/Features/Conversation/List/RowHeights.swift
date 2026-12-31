import AppKit
import ChatCore

/// A long history needs an exact scroll range, but only the rows near the reader need
/// to keep their Core Text lines. The other layouts live for at most one batch.
struct RowHeights: Sendable {
    private(set) var values: [CGFloat]
    private(set) var nearby: [(Int, RowLayout)] = []
    private(set) var firstUnread: Int?

    init(values: [CGFloat]) { self.values = values }

    init(_ rows: [MessageRow], by measure: RowMeasure, keeping range: Range<Int>) {
        self.init(values: [])
        values.reserveCapacity(rows.count)
        var known: [RowHeight: Int] = [:]
        append(rows[...], by: measure, keeping: range, known: &known)
    }

    /// Repeated text such as bot notices can reuse a height within this measurement.
    /// In rows the name and time have a fixed height. A bubble's time can wrap.
    private struct RowHeight: Hashable, Sendable {
        let blocks: [TextBlock]
        let startsGroup: Bool
        let files: [FileRow]
        let link: LinkCard?
        let reactions: [EmojiReaction]
        let hasReplies: Bool

        init?(_ row: MessageRow) {
            guard row.kind == .message, !row.isRoot, !row.isCut, row.state == .sent,
                  row.cards.isEmpty else { return nil }
            (blocks, startsGroup) = (row.blocks, row.startsGroup)
            (files, link, reactions) = (row.files, row.link, row.reactions)
            // The reply button always occupies one line, regardless of the count.
            hasReplies = row.replies != nil
        }
    }

    @concurrent static func measure(_ rows: [MessageRow], by measure: RowMeasure, keeping range: Range<Int>) async -> Self? {
        var result = Self(values: [])
        result.values.reserveCapacity(rows.count)
        var known: [RowHeight: Int] = [:]
        for start in stride(from: 0, to: rows.count, by: 128) {
            guard !Task.isCancelled else { return nil }
            autoreleasepool {
                let batch = rows[start..<min(start + 128, rows.count)]
                result.append(batch, by: measure, keeping: range, known: &known)
            }
        }
        return result
    }

    private mutating func append(_ rows: ArraySlice<MessageRow>, by measure: RowMeasure, keeping range: Range<Int>,
                                 known: inout [RowHeight: Int]) {
        if firstUnread == nil { firstUnread = rows.firstIndex { $0.kind == .new } }
        // Decide which rows share a height before starting workers. Copy it only
        // after they have finished, so no worker waits on another row.
        let sources = measure.style == .rows && rows.count > 8 ? rows.indices.map { index -> Int in
            guard !range.contains(index), let key = RowHeight(rows[index]) else { return index }
            // Keep the lookup bounded even if the whole conversation is unique.
            if known.count >= 256 { known.removeAll(keepingCapacity: true) }
            return known.updateValue(index, forKey: key) ?? index
        } : []
        typealias Size = (height: CGFloat, layout: RowLayout?)
        @Sendable func size(at index: Int) -> Size {
            if !sources.isEmpty, sources[index - rows.startIndex] != index { return (0, nil) }
            guard range.contains(index) else { return (measure.height(rows[index]), nil) }
            let layout = measure.layout(rows[index])
            return (layout.height, layout)
        }
        let sizes = rows.count <= 8 ? rows.indices.map(size) : [Size](unsafeUninitializedCapacity: rows.count) { room, count in
            // Each index is written once, by one thread.
            nonisolated(unsafe) let start = room.baseAddress!
            // Limit simultaneous Core Text allocations while walking a long history.
            let workers = min(4, rows.count)
            DispatchQueue.concurrentPerform(iterations: workers) { worker in
                autoreleasepool {
                    for offset in stride(from: worker, to: rows.count, by: workers) {
                        (start + offset).initialize(to: size(at: rows.startIndex + offset))
                    }
                }
            }
            count = rows.count
        }
        for (offset, size) in sizes.enumerated() {
            let index = rows.startIndex + offset
            let source = sources.isEmpty ? index : sources[offset]
            values.append(source == index ? size.height : values[source])
            if let layout = size.layout { nearby.append((index, layout)) }
        }
    }
}
