import AppKit
import ChatCore
import DesignSystem

/// The parts of a message put below each other, from `y` on.
struct Sheet {
    let maker: TextMaker
    /// Pictures reach nearly to its edge, so words below them stand in a little.
    let isInBubble: Bool
    private let heightOnly: Bool
    var y: CGFloat = 0
    var widest: CGFloat = 0
    /// How far the last line reaches when the message ends with words, else nothing.
    var lastLine: CGFloat?
    var pieces: [RowLayout.Piece] = []
    var targets: [RowLayout.Target] = []

    init(maker: TextMaker, isInBubble: Bool = false, heightOnly: Bool = false) {
        (self.maker, self.isInBubble, self.heightOnly) = (maker, isInBubble, heightOnly)
    }

    func layout(width: CGFloat) -> RowLayout {
        RowLayout(width: width, height: y, pieces: pieces, targets: targets)
    }

    mutating func add(_ text: TextBox, x: CGFloat) {
        guard !heightOnly else { return }
        pieces.append(.text(text, CGPoint(x: x, y: y)))
        targets += text.links.map { .init(box: $0.0.offsetBy(dx: x, dy: y), action: .link($0.1), hint: $0.1.hasPrefix("matter-moka:") ? nil : $0.1) }
    }

    mutating func nameLine(_ row: MessageRow, x: CGFloat, room: CGFloat, time day: String? = nil) {
        let singleLine: CGFloat = 21
        if heightOnly, day == nil { return y += singleLine }
        let name = TextBox(maker.plain(row.author, size: 14, weight: .semibold), width: room - (row.isBot || !row.priority.isEmpty || row.isEdited || row.isPinned ? 130 : 60), lineHeight: 20, mostLines: 1)
        add(name, x: x)
        targets.append(.init(box: CGRect(x: x, y: y, width: name.size.width, height: 20), action: .person(row.authorId)))
        var end = x + name.size.width + 8
        func tag(_ words: String, _ role: Theme.Role, _ ground: Theme.Role) {
            let text = TextBox(maker.plain(words, size: 10.5, weight: .bold, role), width: 100, lineHeight: 14)
            pieces.append(.box(CGRect(x: end, y: y + 2, width: text.size.width + 12, height: 16), corner: 8, ground))
            pieces.append(.text(text, CGPoint(x: end + 6, y: y + 3)))
            end += text.size.width + 20
        }
        if row.isBot { tag("BOT", .secondary, .selected) }
        if row.priority == "urgent" { tag("URGENT", .red, .redGround) }
        if row.priority == "important" { tag("IMPORTANT", .mark, .wash) }
        // A narrow place, such as a thread, puts the day below the name.
        var words = RowMeasure.time(row.timeMs)
        if row.isEdited { words += " · edited" }
        if row.isPinned { words += " · pinned" }
        // Among messages of many channels no line says which day it is.
        if !row.place.isEmpty, !RowMeasure.isToday(row.timeMs) { words = "\(RowMeasure.day(row.timeMs)), \(words)" }
        if !row.place.isEmpty { words += " · \(row.place)" }
        if let day {
            y += 18
            add(TextBox(maker.plain("\(day), \(words)", size: 11.5, .tertiary), width: room, lineHeight: 17, mostLines: 1), x: x)
            return y += 18
        }
        add(TextBox(maker.plain(words, size: 11.5, .tertiary), width: max(80, x + room - end), lineHeight: 20, mostLines: 1), x: end)
        y += singleLine
    }

    /// The words, pictures and files.
    mutating func content(_ row: MessageRow, x: CGFloat, room: CGFloat) {
        for (index, block) in row.blocks.enumerated() {
            if index > 0 { y += block.kind.isItem && row.blocks[index - 1].kind.isItem ? 2 : 7 }
            add(block, x: x, room: room)
        }
        if row.isCut {
            y += 4
            let more = TextBox(maker.plain("Show all", size: 12.5, weight: .semibold, .mark), width: room, lineHeight: 18)
            targets.append(.init(box: CGRect(x: x, y: y, width: more.size.width, height: 18), action: .expand))
            pieces.append(.text(more, CGPoint(x: x, y: y)))
            (widest, lastLine) = (max(widest, more.size.width), nil)
            y += 18
        }
        if !row.files.isEmpty { add(files: row.files, isSending: row.state == .sending, x: x, room: room) }
        if let link = row.link { add(link: link, x: x, room: room) }
        for card in row.cards { add(card, x: x, room: room) }
    }

    private mutating func add(_ block: TextBlock, x: CGFloat, room: CGFloat) {
        let inset = CGFloat(block.quote) * 14 + CGFloat(block.indent) * 20
        let start = y
        var left = x + inset
        let width = room - inset
        lastLine = nil
        switch block.kind {
        case .paragraph:
            let text = TextBox(maker.text(block.spans, block.quote > 0 ? .secondary : .text, growsEmoji: block.quote == 0), width: width, lineHeight: TextMaker.lineHeight).written()
            add(text, x: left)
            y += text.size.height
            widest = max(widest, inset + text.size.width)
            lastLine = inset + text.lastLineWidth
        case .heading(let level):
            let size: CGFloat = level == 1 ? 20 : level == 2 ? 17.5 : 15.5
            let text = TextBox(maker.text(block.spans, size: size, weight: .bold), width: width, lineHeight: size + 7).written()
            add(text, x: left)
            y += text.size.height
            widest = max(widest, inset + text.size.width)
        case .item(let marker, let checked):
            if let checked {
                pieces.append(.symbol(checked ? "checkmark.square.fill" : "square", CGRect(x: left + 1, y: y + 3, width: 14, height: 14), checked ? .mark : .tertiary))
            } else if !heightOnly {
                let sign = TextBox(maker.plain(marker.isEmpty ? "•" : marker, .secondary), width: 60, lineHeight: TextMaker.lineHeight)
                pieces.append(.text(sign, CGPoint(x: left + (marker.isEmpty ? 4 : 0), y: y)))
            }
            left += 22
            let text = TextBox(maker.text(block.spans), width: width - 22, lineHeight: TextMaker.lineHeight).written()
            add(text, x: left)
            y += max(text.size.height, TextMaker.lineHeight)
            widest = max(widest, inset + 22 + text.size.width)
            lastLine = inset + 22 + text.lastLineWidth
        case .code(let language, let code):
            let text = TextBox(maker.code(code), width: width - 28, lineHeight: 18).written()
            let name = TextBox(maker.plain(language, size: 11, weight: .semibold, .tertiary), width: 100, lineHeight: 14, mostLines: 1)
            let box = CGRect(x: left, y: y, width: min(width, max(text.size.width + 28 + (language.isEmpty ? 0 : name.size.width + 20), 120)), height: text.size.height + 20)
            pieces.append(.box(box, corner: 12, .code, border: .line))
            if !language.isEmpty { pieces.append(.text(name, CGPoint(x: box.maxX - 12 - name.size.width, y: y + 9))) }
            pieces.append(.text(text, CGPoint(x: left + 14, y: y + 10)))
            y = box.maxY
            widest = max(widest, inset + box.width)
        case .table(let columns, let cells):
            add(cells: cells, columns: Int(columns), x: left, room: width)
        case .rule:
            pieces.append(.box(CGRect(x: left, y: y + 6, width: width, height: 1), corner: 0, .line))
            y += 13
            widest = max(widest, room)
        }
        for level in 0..<Int(block.quote) {
            pieces.append(.box(CGRect(x: x + CGFloat(level) * 14, y: start, width: 3, height: y - start), corner: 1.5, .faint))
        }
    }

    private mutating func add(cells: [[Span]], columns: Int, x: CGFloat, room: CGFloat) {
        guard columns > 0 else { return }
        let texts = cells.enumerated().map { maker.text($0.element, size: 13, weight: $0.offset < columns ? .semibold : .regular) }
        var widths = [CGFloat](repeating: 40, count: columns)
        for (index, text) in texts.enumerated() {
            widths[index % columns] = max(widths[index % columns], TextBox(text, width: 260, lineHeight: 18).size.width + 20)
        }
        let wanted = widths.reduce(0, +)
        if wanted > room { widths = widths.map { $0 * room / wanted } }
        let top = y, whole = widths.reduce(0, +), ground = pieces.count
        for start in stride(from: 0, to: texts.count, by: columns) {
            let boxes = (0..<columns).map { TextBox(texts[start + $0], width: widths[$0] - 20, lineHeight: 18).written() }
            var left = x
            for (box, width) in zip(boxes, widths) {
                let base = y
                y += 6
                add(box, x: left + 10)
                y = base
                left += width
            }
            y += (boxes.map(\.size.height).max() ?? 18) + 12
            if start + columns < texts.count { pieces.append(.box(CGRect(x: x, y: y - 0.5, width: whole, height: 1), corner: 0, .line)) }
        }
        pieces.insert(.box(CGRect(x: x, y: top, width: whole, height: y - top), corner: 10, .raised, border: .line), at: ground)
        widest = max(widest, whole)
    }

    /// One picture as large as it may be, several side by side.
    private mutating func add(images: [FileRow], x: CGFloat, room: CGFloat) {
        if y > 0, widest > 0 { y += 7 }
        lastLine = nil
        let whole = min(room, images.count == 1 ? 420 : 540)
        let perLine = images.count == 1 ? 1 : 2
        for start in stride(from: 0, to: images.count, by: perLine) {
            let line = images[start..<min(start + perLine, images.count)]
            let width = (whole - 4 * CGFloat(line.count - 1)) / CGFloat(line.count)
            var sizes: [CGSize] = line.map {
                let (wide, high) = (CGFloat($0.width), CGFloat($0.height))
                let scale = min(width / wide, 300 / high, 1)
                return CGSize(width: max(60, wide * scale), height: max(44, high * scale))
            }
            if line.count > 1 { sizes = sizes.map { _ in CGSize(width: width, height: (width * 0.62).rounded()) } }
            var left = x
            for (file, size) in zip(line, sizes) {
                let box = CGRect(origin: CGPoint(x: left, y: y), size: size)
                pieces.append(.image(id: file.id, box))
                targets.append(.init(box: box, action: .file(file), hint: file.name))
                left += size.width + 4
            }
            widest = max(widest, left - 4 - x)
            y += (sizes.map(\.height).max() ?? 0) + 4
        }
    }

    /// What a link leads to, beside a bar and without a frame: it stands in messages that have one.
    /// A click anywhere on it opens the link.
    private mutating func add(link: LinkCard, x: CGFloat, room: CGFloat) {
        if y > 0, widest > 0 { y += 7 }
        lastLine = nil
        let isPicture = link.title.isEmpty
        let whole = min(room, 420), inset: CGFloat = isPicture ? 0 : 14
        let top = y
        if !isPicture {
            y += 1
            for (words, size, weight, role, lines) in [(link.site, 11.5, NSFont.Weight.medium, Theme.Role.tertiary, 1), (link.title, 13.5, .semibold, .mark, 2), (link.about, 12.5, .regular, .secondary, 3)] as [(String, CGFloat, NSFont.Weight, Theme.Role, Int)] where !words.isEmpty {
                let text = TextBox(maker.plain(words, size: size, weight: weight, role), width: whole - 2 * inset, lineHeight: size + 4.5, mostLines: lines)
                pieces.append(.text(text, CGPoint(x: x + inset, y: y)))
                y += text.size.height + 2
            }
        }
        var width = whole
        if !link.picture.isEmpty, link.width > 0, link.height > 0 {
            if !isPicture { y += 6 }
            let (wide, high) = (CGFloat(link.width), CGFloat(link.height))
            let scale = min((whole - 2 * inset) / wide, 220 / high, 1)
            let size = CGSize(width: max(60, wide * scale), height: max(44, high * scale))
            pieces.append(.image(id: link.picture, CGRect(x: x + inset, y: y, width: size.width, height: size.height)))
            y += size.height + (isPicture ? 0 : 4)
            if isPicture { width = size.width }
        }
        if !isPicture {
            pieces.append(.box(CGRect(x: x, y: top, width: 3, height: y - top), corner: 1.5, .mark))
        }
        targets.append(.init(box: CGRect(x: x, y: top, width: width, height: y - top), action: .link(link.url), hint: link.url))
        widest = max(widest, width)
    }

    /// What a bot put into a message: its words beside a bar, and its buttons below them.
    private mutating func add(_ card: BotCard, x: CGFloat, room: CGFloat) {
        if y > 0, widest > 0 { y += 8 }
        let inset: CGFloat = 14, whole = min(room, 560), top = y
        for (index, block) in card.blocks.enumerated() {
            if index > 0 { y += 6 }
            add(block, x: x + inset, room: whole - inset)
        }
        widest = min(room, widest + inset)
        if !card.actions.isEmpty { add(card.actions, x: x + inset, room: whole - inset) }
        pieces.append(.box(CGRect(x: x, y: top, width: 3, height: y - top), corner: 1.5, card.role))
        lastLine = nil
    }

    private mutating func add(_ actions: [BotAction], x: CGFloat, room: CGFloat) {
        let high: CGFloat = 30, gap: CGFloat = 7
        if y > 0 { y += 9 }
        var used: CGFloat = 0
        for action in actions {
            let arrow: CGFloat = action.isMenu ? 16 : 0
            let words = action.isMenu && !action.chosen.isEmpty ? action.chosen : action.title
            let text = TextBox(maker.plain(words, size: 12.5, weight: .semibold, action.isDisabled ? .tertiary : action.isRed ? .red : action.isMain ? .mark : .text), width: min(room, 260) - 28 - arrow, lineHeight: 16, mostLines: 1)
            let width = text.size.width + 28 + arrow
            if used > 0, used + width > room { (used, y) = (0, y + high + gap) }
            let box = CGRect(x: x + used, y: y, width: width, height: high)
            pieces.append(.box(box, corner: high / 2, action.isRed ? .redGround : action.isMain ? .wash : .selected))
            pieces.append(.text(text, CGPoint(x: box.minX + 14, y: box.minY + 7)))
            if action.isMenu { pieces.append(.symbol("chevron.down", CGRect(x: box.maxX - 23, y: box.midY - 4.5, width: 9, height: 9), .secondary)) }
            if !action.isDisabled { targets.append(.init(box: box, action: action.isMenu ? .choose(action) : .press(action))) }
            used += width + gap
            widest = max(widest, used + 14)
        }
        y += high
    }

    private mutating func add(files: [FileRow], isSending: Bool, x: CGFloat, room: CGFloat) {
        let first = targets.count
        /// Where pictures and films are, which show in their middle how far they are.
        var media = CGRect.null
        let images = files.filter { $0.kind == .image && $0.width > 0 && $0.height > 0 }
        if !images.isEmpty { add(images: images, x: x, room: room) }
        media = targets[first...].reduce(media) { $0.union($1.box) }
        for file in files where !images.contains(file) {
            if y > 0, widest > 0 { y += 6 }
            lastLine = nil
            let own = targets.count
            var isCard = false
            switch file.kind {
            case .film: add(film: file, x: x, room: room)
            case .sound where !isSending: add(sound: file, x: x, room: room)
            case .pages where file.previewID != nil, .words where file.previewID != nil: add(pages: file, x: x, room: room)
            default:
                add(file: file, isSending: isSending, x: x, room: room)
                isCard = true
            }
            if !isCard { media = targets[own...].reduce(media) { $0.union($1.box) } }
        }
        guard isSending else { return }
        // Nothing of them does anything yet.
        targets.removeSubrange(first...)
        guard !media.isNull else { return }
        let side: CGFloat = min(56, media.height - 6)
        pieces.append(.progress(CGRect(x: media.midX - side / 2, y: media.midY - side / 2, width: side, height: side)))
    }

    private func size(of file: FileRow) -> String { ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file) }

    /// Below what is shown of a file. In a bubble the size has a line of its own, which the time shares.
    private mutating func caption(_ file: FileRow, x: CGFloat, width: CGFloat) {
        let size = TextBox(maker.plain(size(of: file), size: 11.5, .tertiary), width: 90, lineHeight: 16)
        let room = isInBubble ? width - 16 : width - size.size.width - 10
        let name = TextBox(maker.fileName(file.name, size: 12, weight: .medium, isInBubble ? .text : .secondary), width: room, lineHeight: 16, mostLines: 1)
        let left = isInBubble ? x + 8 : x
        pieces.append(.text(name, CGPoint(x: left, y: y)))
        if isInBubble {
            y += 17
            lastLine = 8 + size.size.width
        }
        pieces.append(.text(size, CGPoint(x: isInBubble ? left : x + width - size.size.width, y: y)))
        y += 17
    }

    /// A still with a sign to play it. It plays at the same place.
    private mutating func add(film: FileRow, x: CGFloat, room: CGFloat) {
        let width = min(room, 400)
        let box = CGRect(x: x, y: y, width: width, height: (width * 9 / 16).rounded())
        pieces.append(.box(box, corner: 14, .code))
        if let id = film.previewID { pieces.append(.image(id: id, box, .whole)) }
        playSign(CGRect(x: box.midX - 24, y: box.midY - 24, width: 48, height: 48), .solid, .mark)
        targets.append(.init(box: box, action: .play(film), hint: "Play \(film.name)"))
        widest = max(widest, width)
        y = box.maxY + 5
        caption(film, x: x, width: width)
    }

    private mutating func playSign(_ box: CGRect, _ ground: Theme.Role, _ sign: Theme.Role) {
        pieces.append(.box(box, corner: box.width / 2, ground))
        // A triangle looks centred a little to the right.
        pieces.append(.symbol("play.fill", box.insetBy(dx: box.width * 0.29, dy: box.width * 0.29).offsetBy(dx: box.width * 0.03, dy: 0), sign))
    }

    private mutating func add(sound: FileRow, x: CGFloat, room: CGFloat) {
        let box = CGRect(x: x, y: y, width: min(room, 340), height: 56)
        let name = TextBox(maker.fileName(sound.name, size: 13, weight: .semibold), width: box.width - 70, lineHeight: 17, mostLines: 1)
        let size = TextBox(maker.plain(size(of: sound), size: 11.5, .tertiary), width: 200, lineHeight: 15)
        pieces.append(.box(box, corner: 14, .raised, border: .line))
        playSign(CGRect(x: x + 11, y: y + 11, width: 34, height: 34), .fillStart, .onFill)
        pieces.append(.text(name, CGPoint(x: x + 56, y: y + 11)))
        pieces.append(.text(size, CGPoint(x: x + 56, y: y + 29)))
        targets.append(.init(box: box, action: .play(sound), hint: "Play \(sound.name)"))
        widest = max(widest, box.width)
        y = box.maxY
    }

    /// The top of the first page. A click opens the whole of it.
    private mutating func add(pages: FileRow, x: CGFloat, room: CGFloat) {
        let width = min(room, 320)
        let box = CGRect(x: x, y: y, width: width, height: 200)
        pieces.append(.box(box, corner: 14, .raised, border: .line))
        pieces.append(.symbol("doc.text.fill", CGRect(x: box.midX - 14, y: box.midY - 14, width: 28, height: 28), .tertiary))
        if let id = pages.previewID { pieces.append(.image(id: id, box, .top)) }
        targets.append(.init(box: box, action: .file(pages), hint: "Open \(pages.name)"))
        widest = max(widest, width)
        y = box.maxY + 5
        caption(pages, x: x, width: width)
    }

    private mutating func add(file: FileRow, isSending: Bool, x: CGFloat, room: CGFloat) {
        let name = TextBox(maker.fileName(file.name, size: 13, weight: .semibold), width: min(room, 340) - 70, lineHeight: 17, mostLines: 1)
        let size = TextBox(maker.plain(size(of: file) + (isSending ? "  ·" : ""), size: 11.5, .tertiary), width: 200, lineHeight: 15)
        let box = CGRect(x: x, y: y, width: max(name.size.width, size.size.width + (isSending ? 44 : 0)) + 70, height: 50)
        pieces.append(.box(box, corner: 13, .raised, border: .line))
        if isSending { pieces.append(.sending(CGRect(x: x + 11, y: y + 11, width: 28, height: 28), number: CGPoint(x: x + 48 + size.size.width + 6, y: y + 26))) } else { pieces.append(.symbol("doc.fill", CGRect(x: x + 14, y: y + 14, width: 22, height: 22), .mark)) }
        pieces.append(.text(name, CGPoint(x: x + 48, y: y + 8)))
        pieces.append(.text(size, CGPoint(x: x + 48, y: y + 26)))
        targets.append(.init(box: box, action: .file(file)))
        widest = max(widest, box.width)
        y = box.maxY
    }

    /// Reactions, the thread, and what to do about a message that was not sent.
    mutating func belongings(_ row: MessageRow, x: CGFloat, room: CGFloat, isFromRight: Bool = false) {
        if !row.reactions.isEmpty { add(reactions: row.reactions, x: x, room: room, isFromRight: isFromRight) }
        if let replies = row.replies {
            y += 6
            let count = TextBox(maker.plain(replies.count == 1 ? "1 reply" : "\(replies.count) replies", size: 12.5, weight: .semibold, .mark), width: 120, lineHeight: 16)
            let last = TextBox(maker.plain("last at \(RowMeasure.time(replies.lastMs))", size: 11.5, .tertiary), width: 160, lineHeight: 16)
            let faces = CGFloat(replies.people.count) * 15 + (replies.people.isEmpty ? 0 : 9)
            let hasTime = replies.lastMs > 0
            let width = 20 + faces + count.size.width + (hasTime ? last.size.width + 8 : 0)
            let box = CGRect(x: isFromRight ? x - width : x, y: y, width: width, height: 28)
            pieces.append(.box(box, corner: 14, .raised))
            for (index, (person, name)) in zip(replies.people, replies.names).enumerated() {
                pieces.append(.face(id: person, name: name, CGRect(x: box.minX + 7 + CGFloat(index) * 15, y: y + 4, width: 20, height: 20)))
            }
            pieces.append(.text(count, CGPoint(x: box.minX + 9 + faces, y: y + 6)))
            if hasTime { pieces.append(.text(last, CGPoint(x: box.minX + 17 + faces + count.size.width, y: y + 6))) }
            targets.append(.init(box: box, action: .thread))
            y = box.maxY
        }
        if case .failed(let reason) = row.state {
            y += 5
            var left = isFromRight ? max(24, x - room) : x
            for (words, role, action) in [("Not sent. \(reason)", Theme.Role.red, nil), ("Try again", .mark, RowLayout.Action.retry), ("Delete", .secondary, .discard)] {
                let text = TextBox(maker.plain(words, size: 12, weight: action == nil ? .regular : .semibold, role), width: max(80, room - 130), lineHeight: 16, mostLines: 1)
                pieces.append(.text(text, CGPoint(x: left, y: y)))
                if let action { targets.append(.init(box: CGRect(x: left - 4, y: y - 3, width: text.size.width + 8, height: 22), action: action)) }
                left += text.size.width + 12
            }
            y += 18
        }
    }

    /// Chips below the message, the person's own filled, and one more to add another.
    private mutating func add(reactions: [EmojiReaction], x: CGFloat, room: CGFloat, isFromRight: Bool) {
        y += 7
        let high: CGFloat = 26, gap: CGFloat = 5
        var used: CGFloat = 0
        func place(_ width: CGFloat) -> CGRect {
            if used > 0, used + width > room { (used, y) = (0, y + high + gap) }
            defer { used += width + gap }
            return CGRect(x: isFromRight ? x - used - width : x + used, y: y, width: width, height: high)
        }
        let signs = TextMaker(ink: maker.ink)
        for reaction in reactions {
            var sign = reaction.emoji.map { TextBox(signs.text([Span(text: "", bold: false, italic: false, strike: false, code: false, link: nil, mention: false, isMe: false, emoji: $0)], size: 13), width: 60, lineHeight: 20, mostLines: 1) }
                ?? TextBox(signs.plain(reaction.glyph.isEmpty ? ":\(reaction.name):" : reaction.glyph, size: reaction.glyph.isEmpty ? 12 : 15), width: 140, lineHeight: 20, mostLines: 1)
            sign.isReactionIcon = reaction.emoji != nil
            let count = TextBox(signs.plain("\(reaction.count)", size: 12.5, weight: .semibold, reaction.isMine ? .text : .secondary), width: 60, lineHeight: 16)
            let box = place(sign.size.width + count.size.width + 23)
            pieces.append(.box(box, corner: high / 2, reaction.isMine ? .mine : .selected, border: reaction.isMine ? .mark : nil))
            pieces.append(.text(sign, CGPoint(x: box.minX + 9, y: box.midY - sign.size.height / 2)))
            pieces.append(.text(count, CGPoint(x: box.minX + sign.size.width + 14, y: box.minY + 5)))
            targets.append(.init(box: box, action: .react(reaction.name)))
        }
        let more = place(36)
        pieces.append(.box(more, corner: high / 2, .raised))
        pieces.append(.symbol("face.smiling", CGRect(x: more.minX + 8, y: more.minY + 6, width: 16, height: 16), .secondary))
        pieces.append(.symbol("plus", CGRect(x: more.minX + 22, y: more.minY + 4, width: 8, height: 8), .secondary))
        targets.append(.init(box: more, action: .chooseReaction, hint: "React"))
        y += high
    }
}

private extension BotCard {
    /// The colours the bots use most have a meaning, which the theme has a shade for. Others are its own.
    var role: Theme.Role { color == "e01e5a" ? .red : color == "ecb22e" ? .amber : color == "2eb67d" ? .green : .mark }
}

private extension BlockKind {
    var isItem: Bool { if case .item = self { true } else { false } }
}
