import AppKit
import ChatCore

/// A piece of text broken into lines, ready to draw. It never changes, so any thread may make it.
struct TextBox: @unchecked Sendable {
    private struct Line {
        let line: CTLine
        /// Where its letters stand, from the top left.
        let base: CGPoint
        let width: CGFloat
        /// Which letters of the text are on it, and how far down it reaches.
        let range: NSRange
        let top: CGFloat, height: CGFloat
    }

    private let lines: [Line]
    let size: CGSize
    let string: String
    /// What somebody wrote, which can be marked and copied.
    private(set) var isWritten = false
    var isReactionIcon = false
    /// The server's own emoji in it, by id.
    private(set) var emoji = Set<String>()
    private var hasBackground = false
    private var hasStrike = false
    private var hasLinks = false
    /// How far the last line reaches, for a time that fits behind it.
    var lastLineWidth: CGFloat { lines.last?.width ?? 0 }

    static let link = NSAttributedString.Key("moka.link")
    /// A coloured ground behind a name or a piece of code.
    static let ground = NSAttributedString.Key("moka.ground")
    /// The colour of a line through the letters, which Core Text does not draw by itself.
    static let strike = NSAttributedString.Key("moka.strike")
    /// The id of one of the server's own emoji.
    static let emoji = NSAttributedString.Key("moka.emoji")

    init(_ text: NSAttributedString, width: CGFloat, lineHeight: CGFloat, mostLines: Int = .max) {
        // Check fonts and collect the extra drawing work in the same pass.
        // Ordinary names, times and messages need no glyph-run walks.
        var text = text, range = CFRange()
        while range.location + range.length < text.length {
            let attributes = CFAttributedStringGetAttributes(text, range.location + range.length, &range) as NSDictionary
            guard attributes[NSAttributedString.Key.font] != nil else {
                text = NSAttributedString(string: text.string, attributes: [.font: Letters.font(size: TextMaker.size)])
                emoji.removeAll()
                (hasBackground, hasStrike, hasLinks) = (false, false, false)
                break
            }
            if let id = attributes[Self.emoji] as? String { emoji.insert(id) }
            hasBackground = hasBackground || attributes[Self.ground] != nil
            hasStrike = hasStrike || attributes[Self.strike] != nil
            hasLinks = hasLinks || attributes[Self.link] != nil
        }
        let setter = CTTypesetterCreateWithAttributedString(text)
        let length = text.length
        var lines: [Line] = [], start = 0, y: CGFloat = 0, widest: CGFloat = 0
        while start < length, lines.count < mostLines {
            let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(max(width, 1))))
            var line = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
            if lines.count == mostLines - 1, start + count < length {
                let rest = CTTypesetterCreateLine(setter, CFRange(location: start, length: 0))
                let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: text.attributes(at: start, effectiveRange: nil)))
                line = CTLineCreateTruncatedLine(rest, Double(width), .end, dots) ?? line
            }
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let full = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
            let used = max(0, full - CGFloat(CTLineGetTrailingWhitespaceWidth(line)))
            // Letters taller than the line, such as big emoji, make room for themselves.
            let height = max(lineHeight, ceil(ascent + descent))
            lines.append(Line(line: line, base: CGPoint(x: 0, y: y + (height - ascent - descent) / 2 + ascent), width: used, range: NSRange(location: start, length: count), top: y, height: height))
            widest = max(widest, used)
            y += height
            start += count
        }
        self.lines = lines
        string = text.string
        size = CGSize(width: ceil(widest), height: y)
    }

    /// `context` counts from the top left.
    func draw(at origin: CGPoint, in context: CGContext, emoji: (String) -> CGImage?) {
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for line in lines {
            let base = CGPoint(x: origin.x + line.base.x, y: origin.y + line.base.y)
            if hasBackground || !self.emoji.isEmpty {
                for run in CTLineGetGlyphRuns(line.line) as! [CTRun] {
                    let attributes = CTRunGetAttributes(run) as NSDictionary
                    let ground = attributes[Self.ground], picture = attributes[Self.emoji] as? String
                    guard ground != nil || picture != nil else { continue }
                    let box = Self.box(of: run, at: base)
                    if let ground {
                        context.setFillColor(ground as! CGColor)
                        context.addPath(CGPath(roundedRect: box.insetBy(dx: -2.5, dy: -1), cornerWidth: 5, cornerHeight: 5, transform: nil))
                        context.fillPath()
                    }
                    if let picture, let image = emoji(picture) { context.drawUpright(image, in: box) }
                }
            }
            context.textPosition = base
            CTLineDraw(line.line, context)
            guard hasStrike else { continue }
            for run in CTLineGetGlyphRuns(line.line) as! [CTRun] {
                guard let color = (CTRunGetAttributes(run) as NSDictionary)[Self.strike] else { continue }
                let box = Self.box(of: run, at: base)
                context.setFillColor(color as! CGColor)
                context.fill(CGRect(x: box.minX, y: base.y - box.height * 0.28, width: box.width, height: 1))
            }
        }
    }

    func written() -> TextBox {
        var new = self
        new.isWritten = true
        return new
    }

    /// How many letters are before the place nearest to a point, from the top left of the text.
    func index(at point: CGPoint) -> Int {
        guard let line = lines.last(where: { $0.top <= point.y }) ?? lines.first else { return 0 }
        let index = CTLineGetStringIndexForPosition(line.line, CGPoint(x: point.x - line.base.x, y: 0))
        // The end of a line that goes on below is before the space it ends with.
        return index == kCFNotFound ? line.range.location : min(max(index, line.range.location), NSMaxRange(line.range))
    }

    /// Behind these letters, one box for each line.
    func boxes(of range: NSRange) -> [CGRect] {
        lines.compactMap { line in
            let part = NSIntersectionRange(line.range, range)
            guard part.length > 0 else { return nil }
            let (one, other) = (CGFloat(CTLineGetOffsetForStringIndex(line.line, part.location, nil)), CGFloat(CTLineGetOffsetForStringIndex(line.line, NSMaxRange(part), nil)))
            return CGRect(x: line.base.x + min(one, other), y: line.top, width: min(abs(other - one), line.width - min(one, other) + 3), height: line.height)
        }
    }

    /// Where a click on each link counts, from the top left of the text.
    var links: [(CGRect, String)] {
        guard hasLinks else { return [] }
        return lines.flatMap { line in
            (CTLineGetGlyphRuns(line.line) as! [CTRun]).compactMap { run in
                guard let link = (CTRunGetAttributes(run) as NSDictionary)[Self.link] as? String else { return nil }
                return (Self.box(of: run, at: line.base).insetBy(dx: 0, dy: -1), link)
            }
        }
    }

    /// Around the letters of a run whose line stands on `base`.
    private static func box(of run: CTRun, at base: CGPoint) -> CGRect {
        var first = CGPoint.zero, ascent: CGFloat = 0, descent: CGFloat = 0
        CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
        let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(), &ascent, &descent, nil))
        return CGRect(x: base.x + first.x, y: base.y - ascent, width: width, height: ascent + descent)
    }
}

extension CGContext {
    /// Pictures stand on their head where y grows downwards.
    func drawUpright(_ image: CGImage, in box: CGRect) {
        saveGState()
        translateBy(x: box.minX, y: box.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: box.size))
        restoreGState()
    }
}
