import AppKit
import ChatCore
import DesignSystem

/// Lays out one row. Everything it needs is a value, so many rows are laid out at once.
struct RowMeasure: Sendable, Equatable {
    var width: CGFloat
    var style: MessageStyle
    var ink: Ink
    /// Words of a search, which are marked wherever they stand.
    var marks: [String] = []

    private var maker: TextMaker { TextMaker(ink: ink, marks: marks) }

    private static let side: CGFloat = 20
    private static let face: CGFloat = 36
    private static let smallFace: CGFloat = 28
    private static let textStart: CGFloat = 68
    /// Longer lines are hard to read.
    private static let widestText: CGFloat = 820
    private static let widestBubble: CGFloat = 520
    /// Pictures and files are looked at closely by opening them.
    private static let widestMedia: CGFloat = 308
    private static let bubbleInset = CGSize(width: 13, height: 8)

    func layout(_ row: MessageRow) -> RowLayout {
        switch row.kind {
        case .day: divider(Self.day(row.timeMs), isNew: false)
        case .new: divider("New", isNew: true)
        case .notice: notice(row)
        case .replies: replies(row.replies?.count ?? 0)
        case .message where row.isRoot: root(row)
        case .message:
            switch style {
            case .rows: across(row)
            case .bubbles(let showsFaces): bubble(row, showsFaces: showsFaces)
            }
        }
    }

    /// Many rows on every core. Called off the main thread for more than a few.
    func layouts(_ rows: ArraySlice<MessageRow>) -> [RowLayout] {
        guard rows.count > 8 else { return rows.map(layout) }
        return [RowLayout](unsafeUninitializedCapacity: rows.count) { room, count in
            // Each index is written once, by one thread.
            nonisolated(unsafe) let start = room.baseAddress!
            DispatchQueue.concurrentPerform(iterations: rows.count) { (start + $0).initialize(to: layout(rows[rows.startIndex + $0])) }
            count = rows.count
        }
    }

    // MARK: Kinds of rows

    private func divider(_ words: String, isNew: Bool) -> RowLayout {
        let maker = TextMaker(ink: ink)
        let text = TextBox(maker.plain(words, size: 11.5, weight: .semibold, isNew ? .red : .secondary), width: width, lineHeight: 16)
        let height: CGFloat = isNew ? 30 : 44
        let x = ((width - text.size.width) / 2).rounded(), y = (height - 16) / 2
        var pieces: [RowLayout.Piece] = []
        if isNew {
            pieces.append(.box(CGRect(x: Self.side, y: height / 2 - 0.5, width: x - Self.side - 12, height: 1), corner: 0, .redGround))
            pieces.append(.box(CGRect(x: x + text.size.width + 12, y: height / 2 - 0.5, width: x - Self.side - 12, height: 1), corner: 0, .redGround))
        } else {
            let plate = CGRect(x: x - 13, y: y - 5, width: text.size.width + 26, height: 26)
            if style == .rows {
                // Across the pane, as the messages are.
                pieces.append(.box(CGRect(x: 0, y: height / 2 - 0.5, width: plate.minX, height: 1), corner: 0, .line))
                pieces.append(.box(CGRect(x: plate.maxX, y: height / 2 - 0.5, width: width - plate.maxX, height: 1), corner: 0, .line))
            }
            pieces.append(.box(plate, corner: 13, style == .rows ? .raised : .solid, border: .line))
        }
        pieces.append(.text(text, CGPoint(x: x, y: y)))
        return RowLayout(width: width, height: height, pieces: pieces, targets: [])
    }

    /// What a thread is about, on a plate of its own.
    private func root(_ row: MessageRow) -> RowLayout {
        var sheet = Sheet(maker: maker)
        let side: CGFloat = 12, inset: CGFloat = 14
        let left = side + inset, room = width - 2 * left
        let face = CGRect(x: left, y: 12 + inset, width: Self.face, height: Self.face)
        sheet.pieces.append(.face(id: row.authorId, name: row.author, face))
        sheet.targets.append(.init(box: face, action: .person(row.authorId)))
        sheet.y = 12 + inset - 1
        sheet.nameLine(row, x: left + Self.face + 11, room: room - Self.face - 11, time: Self.isToday(row.timeMs) ? nil : Self.day(row.timeMs))
        sheet.y = face.maxY + 9
        sheet.content(row, x: left, room: room)
        sheet.belongings(row, x: left, room: room)
        let plate = CGRect(x: side, y: 12, width: width - 2 * side, height: sheet.y + inset - 12)
        sheet.pieces.insert(.box(plate, corner: 16, .raised), at: 0)
        return RowLayout(width: width, height: plate.maxY + 4, pieces: sheet.pieces, targets: sheet.targets)
    }

    private func replies(_ count: UInt32) -> RowLayout {
        let text = TextBox(TextMaker(ink: ink).plain(count == 1 ? "1 reply" : "\(count) replies", size: 12, weight: .semibold, .secondary), width: width, lineHeight: 16)
        let line = Self.side + text.size.width + 12
        return RowLayout(width: width, height: 34, pieces: [
            .text(text, CGPoint(x: Self.side, y: 12)), .box(CGRect(x: line, y: 20, width: max(0, width - line - Self.side), height: 1), corner: 0, .line)
        ], targets: [])
    }

    private func notice(_ row: MessageRow) -> RowLayout {
        let text = TextBox(TextMaker(ink: ink).text(row.blocks.flatMap(\.spans), size: 12.5, .tertiary), width: width - 2 * Self.side - 40, lineHeight: 17)
        let x = style == .rows ? Self.textStart : ((width - text.size.width) / 2).rounded()
        // On a wallpaper words need a ground.
        let plate = CGRect(x: x - 11, y: 5, width: text.size.width + 22, height: text.size.height + 6)
        let ground: [RowLayout.Piece] = style == .rows ? [] : [.box(plate, corner: 11, .solid)]
        return RowLayout(width: width, height: text.size.height + 16, pieces: ground + [.text(text, CGPoint(x: x, y: 8))], targets: [])
    }

    private func across(_ row: MessageRow) -> RowLayout {
        var sheet = Sheet(maker: maker)
        let x = Self.textStart, room = min(width - x - 24, Self.widestText)
        if row.startsGroup {
            let face = CGRect(x: Self.side, y: 10, width: Self.face, height: Self.face)
            sheet.pieces.append(.face(id: row.authorId, name: row.author, face))
            sheet.targets.append(.init(box: face, action: .person(row.authorId)))
            sheet.y = 9
            sheet.nameLine(row, x: x, room: room)
        } else {
            sheet.y = 3
        }
        sheet.content(row, x: x, room: room)
        sheet.belongings(row, x: x, room: room)
        let height = max(sheet.y + 3, row.startsGroup ? 10 + Self.face + 5 : 0)
        return RowLayout(width: width, height: height, pieces: sheet.pieces, targets: sheet.targets)
    }

    private func bubble(_ row: MessageRow, showsFaces: Bool) -> RowLayout {
        let isMine = row.isMine
        let start = showsFaces ? Self.side + Self.smallFace + 9 : Self.side
        // A few emoji need no bubble, and pictures and files fill theirs.
        let isBare = row.files.isEmpty && row.link == nil && row.cards.isEmpty && row.blocks.count == 1 && row.blocks[0].quote == 0 && row.blocks[0].kind == .paragraph && TextMaker.isOnlyEmoji(row.blocks[0].spans)
        let isMedia = row.blocks.isEmpty && !row.files.isEmpty && row.link == nil && row.cards.isEmpty
        let isPictures = isMedia && row.files.allSatisfy { $0.kind == .image && $0.width > 0 && $0.height > 0 }
        let inset = isBare ? .zero : isMedia ? CGSize(width: 4, height: 4) : Self.bubbleInset
        let room = min((width - start - Self.side) * 0.78, isMedia ? Self.widestMedia : Self.widestBubble) - 2 * inset.width
        var inner = Sheet(maker: maker, isInBubble: isMedia)
        inner.content(row, x: 0, room: room)
        let time = TextBox(inner.maker.plain(Self.time(row.timeMs) + (row.isEdited ? " · edited" : ""), size: 11, .tertiary), width: 200, lineHeight: 14)
        // One's own say whether they are on the server.
        let timeWidth = time.size.width + (isMine ? 15 : 0)
        // Words beside a picture's edge keep a little more from it.
        let end: CGFloat = isMedia ? 8 : 0
        if isPictures {
            // The time lies on the picture. Below each there is a gap that the last one does not need.
            inner.y -= 4
            inner.widest = max(inner.widest, timeWidth + 24)
        } else if let line = inner.lastLine, line + timeWidth + end + 10 <= room {
            // It stands behind the last line where it fits.
            inner.widest = max(inner.widest, line + timeWidth + end + 10)
        } else {
            inner.y += 15
            inner.widest = max(inner.widest, timeWidth + end)
        }
        let size = CGSize(width: inner.widest + 2 * inset.width, height: inner.y + 2 * inset.height)

        var sheet = Sheet(maker: maker)
        sheet.y = row.startsGroup ? 9 : 2
        if showsFaces, !isMine, row.startsGroup {
            let name = TextBox(sheet.maker.plain(row.author, size: 11.5, weight: .semibold, .secondary), width: 300, lineHeight: 16, mostLines: 1)
            sheet.pieces.append(.text(name, CGPoint(x: start + 4, y: sheet.y)))
            sheet.y += 18
        }
        let place = CGPoint(x: isMine ? width - Self.side - size.width : start, y: sheet.y)
        let box = CGRect(origin: place, size: size)
        if !isBare { sheet.pieces.append(.bubble(box, isMine: isMine, tail: row.endsGroup)) }
        let origin = CGPoint(x: place.x + inset.width, y: place.y + inset.height)
        sheet.pieces += inner.pieces.map { $0.moved(by: origin) }
        sheet.targets += inner.targets.map { .init(box: $0.box.offsetBy(dx: origin.x, dy: origin.y), action: $0.action, hint: $0.hint) }
        let clock = CGPoint(x: box.maxX - inset.width - end - timeWidth, y: box.maxY - (isPictures ? 23 : inset.height + 15))
        if isPictures || isBare { sheet.pieces.append(.box(CGRect(x: clock.x - 7, y: clock.y - 2, width: timeWidth + 14, height: 18), corner: 9, .solid)) }
        sheet.pieces.append(.text(time, clock))
        if isMine { sheet.pieces.append(.symbol(row.state == .sent ? "checkmark" : "clock", CGRect(x: clock.x + timeWidth - 11, y: clock.y + 2, width: 11, height: 10), .tertiary)) }
        sheet.y = box.maxY
        if showsFaces, !isMine, row.endsGroup {
            let face = CGRect(x: Self.side, y: box.maxY - Self.smallFace, width: Self.smallFace, height: Self.smallFace)
            sheet.pieces.append(.face(id: row.authorId, name: row.author, face))
            sheet.targets.append(.init(box: face, action: .person(row.authorId)))
        }
        sheet.belongings(row, x: isMine ? width - Self.side : start, room: room, isFromRight: isMine)
        return RowLayout(width: width, height: sheet.y + 2, pieces: sheet.pieces, targets: sheet.targets)
    }

    // MARK: Words

    static func time(_ milliseconds: Int64) -> String { clock.string(from: Date(timeIntervalSince1970: Double(milliseconds) / 1000)) }

    static func isToday(_ milliseconds: Int64) -> Bool { Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double(milliseconds) / 1000)) }

    static func day(_ milliseconds: Int64) -> String { calendar.string(from: Date(timeIntervalSince1970: Double(milliseconds) / 1000)) }

    // Date formatters are safe to read from several threads once they are set up.
    private static let clock: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .none
        format.timeStyle = .short
        return format
    }()
    private static let calendar: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .full
        format.timeStyle = .none
        format.doesRelativeDateFormatting = true
        return format
    }()
}

extension RowLayout.Piece {
    func moved(by offset: CGPoint) -> Self {
        func move(_ box: CGRect) -> CGRect { box.offsetBy(dx: offset.x, dy: offset.y) }
        return switch self {
        case .text(let text, let at): .text(text, CGPoint(x: at.x + offset.x, y: at.y + offset.y))
        case .box(let box, let corner, let role, let border): .box(move(box), corner: corner, role, border: border)
        case .bubble(let box, let isMine, let tail): .bubble(move(box), isMine: isMine, tail: tail)
        case .face(let id, let name, let box): .face(id: id, name: name, move(box))
        case .image(let id, let box, let fit): .image(id: id, move(box), fit)
        case .progress(let box): .progress(move(box))
        case .sending(let box, let number): .sending(move(box), number: CGPoint(x: number.x + offset.x, y: number.y + offset.y))
        case .symbol(let name, let box, let role): .symbol(name, move(box), role)
        }
    }
}
