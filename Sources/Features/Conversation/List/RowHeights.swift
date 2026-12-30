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
        append(rows[...], by: measure, keeping: range)
    }

    @concurrent static func measure(_ rows: [MessageRow], by measure: RowMeasure, keeping range: Range<Int>) async -> Self? {
        var result = Self(values: [])
        result.values.reserveCapacity(rows.count)
        for start in stride(from: 0, to: rows.count, by: 128) {
            guard !Task.isCancelled else { return nil }
            autoreleasepool {
                result.append(rows[start..<min(start + 128, rows.count)], by: measure, keeping: range)
            }
        }
        return result
    }

    private mutating func append(_ rows: ArraySlice<MessageRow>, by measure: RowMeasure, keeping range: Range<Int>) {
        if firstUnread == nil { firstUnread = rows.firstIndex { $0.kind == .new } }
        let layouts = measure.layouts(rows)
        values.append(contentsOf: layouts.lazy.map(\.height))
        for index in range.clamped(to: rows.indices) { nearby.append((index, layouts[index - rows.startIndex])) }
    }
}
