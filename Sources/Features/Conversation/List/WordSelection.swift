import AppKit

/// The words of a message that are marked with the pointer. The box one writes in keeps the cursor
/// meanwhile, so copying asks here: see `WritingView` and the app's delegate.
@MainActor
public enum WordSelection {
    private(set) static weak var view: MessageRowView?

    /// What is marked, or `nil`.
    public static var words: String? { view?.selectedWords }

    /// What is marked in one message.
    static func words(in key: String) -> String? { view?.key == key ? words : nil }

    /// `false` when nothing is marked.
    @discardableResult public static func copy() -> Bool {
        guard let words else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
        return true
    }

    /// Only one message has marked words at a time.
    static func begin(in new: MessageRowView?) {
        if view !== new { view?.unselect() }
        view = new
    }
}

extension RowLayout {
    /// A place between two letters: which text of the row, and how many letters are before it.
    struct Spot: Comparable {
        let text: Int
        let index: Int
        static func < (one: Self, other: Self) -> Bool { (one.text, one.index) < (other.text, other.index) }
    }

    /// The texts that belong to what somebody wrote, not names, times or buttons.
    var words: [(text: TextBox, place: CGPoint)] {
        pieces.compactMap { if case .text(let text, let place) = $0, text.isWritten { (text, place) } else { nil } }
    }

    /// The nearest place to a point, which may lie beside or below the words.
    func spot(at point: CGPoint) -> Spot? {
        let words = words
        func away(_ index: Int) -> CGFloat {
            let box = CGRect(origin: words[index].place, size: words[index].text.size)
            let (across, down) = (max(box.minX - point.x, 0, point.x - box.maxX), max(box.minY - point.y, 0, point.y - box.maxY))
            // Lines go before columns, as one reads.
            return down * 1000 + across
        }
        guard let nearest = words.indices.min(by: { away($0) < away($1) }) else { return nil }
        let (text, place) = words[nearest]
        return Spot(text: nearest, index: text.index(at: CGPoint(x: point.x - place.x, y: point.y - place.y)))
    }

    /// The word around a place, or the whole paragraph.
    func around(_ spot: Spot, isParagraph: Bool) -> ClosedRange<Spot>? {
        let text = words[spot.text].text.string as NSString
        guard text.length > 0 else { return nil }
        let at = min(spot.index, text.length - 1)
        let range = isParagraph ? text.paragraphRange(for: NSRange(location: at, length: 0)) : NSAttributedString(string: text as String).doubleClick(at: at)
        return Spot(text: spot.text, index: range.location)...Spot(text: spot.text, index: NSMaxRange(range))
    }

    private func parts(of range: ClosedRange<Spot>) -> [(text: TextBox, place: CGPoint, range: NSRange)] {
        let words = words
        guard words.indices.contains(range.lowerBound.text), words.indices.contains(range.upperBound.text) else { return [] }
        return (range.lowerBound.text...range.upperBound.text).compactMap { index in
            let (text, place) = words[index], length = (text.string as NSString).length
            let from = index == range.lowerBound.text ? min(range.lowerBound.index, length) : 0
            let to = index == range.upperBound.text ? min(range.upperBound.index, length) : length
            return to > from ? (text, place, NSRange(location: from, length: to - from)) : nil
        }
    }

    func boxes(of range: ClosedRange<Spot>) -> [CGRect] {
        parts(of: range).flatMap { part in part.text.boxes(of: part.range).map { $0.offsetBy(dx: part.place.x, dy: part.place.y) } }
    }

    /// Paragraphs stand on lines of their own, and cells of a table beside each other.
    func string(of range: ClosedRange<Spot>) -> String {
        var result = "", last: CGFloat?
        for part in parts(of: range) {
            if let last { result += abs(last - part.place.y) < 1 ? "\t" : "\n" }
            result += (part.text.string as NSString).substring(with: part.range)
            last = part.place.y
        }
        return result
    }
}
