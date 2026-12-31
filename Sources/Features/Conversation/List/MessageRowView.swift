import AppKit
import ChatCore
import DesignSystem

/// Draws one row from its layout. There are only as many of these as fit on the screen.
final class MessageRowView: NSView, NSViewToolTipOwner {
    lazy var artwork = RowArtwork()
    var act: (RowLayout.Action) -> Void = { _ in }
    var askedForMenu: (NSPoint) -> Void = { _ in }

    private var row: RowLayout?
    /// Format participant names only when VoiceOver asks for the actions.
    private var reactions: [EmojiReaction] = []
    private let sheet = CALayer()
    /// Over the marked words. A layer of its own, so that nothing is drawn again while one marks.
    private var marker: CAShapeLayer?
    private var selection: ClosedRange<RowLayout.Spot>? { didSet { if selection != oldValue { showSelection() } } }
    /// Where the marking began: a place, or a whole word or paragraph.
    private var origin: ClosedRange<RowLayout.Spot>?
    private var clicks = 1
    private var began = CGPoint.zero
    private(set) var key = ""
    /// Light over the files that are still loading, by file.
    private var skeletons: [String: SkeletonLayer] = [:]
    private var ink: Ink?
    private var pictures: Pictures?
    private var emoji: @MainActor (String) -> CGImage? = { _ in nil }
    private var pressed: RowLayout.Action?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.addSublayer(sheet)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// The ground under the pointer goes from side to side, as rows do.
    var isAcross = false
    /// How much of the message is on the server.
    var share = 0.0 { didSet { if share != oldValue { needsDisplay = true } } }

    /// Shows a player over the still it belongs to, or takes one away that was for another row.
    func host(_ player: InlinePlayer?) {
        guard let player, let place = row?.place(of: player.file) else {
            return subviews.forEach { $0.removeFromSuperview() }
        }
        for view in subviews where view !== player.view { view.removeFromSuperview() }
        if player.view.superview !== self { addSubview(player.view) }
        player.view.frame = place
    }

    /// Something stands over the list, so the cursor is not for what is written here.
    var isCovered = false { didSet { if isCovered != oldValue { window?.invalidateCursorRects(for: self) } } }
    var isPointed = false { didSet { if isPointed != oldValue { showGround() } } }
    private var isHovered = false

    func setHovered(_ hovered: Bool, animated: Bool = false) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        showGround(animated: animated)
    }

    func show(_ layout: RowLayout, row message: MessageRow, ink: Ink, pictures: Pictures) {
        emoji = pictures.emojiForRow()
        reactions = message.reactions
        // The table can reuse this view between mouse down and mouse up.
        if key != message.key { pressed = nil }
        let wasMarking = selection != nil || origin != nil
        let keepMark = wasMarking && key == message.key && row?.words.map(\.text.string) == layout.words.map(\.text.string)
        (self.row, self.ink, self.pictures, key) = (layout, ink, pictures, message.key)
        if keepMark { showSelection() }
        else if wasMarking { unselect() }
        // Files say with a ring how far they are.
        alphaValue = message.state == .sending && message.files.isEmpty ? 0.55 : 1
        setAccessibilityElement(message.kind != .day && message.kind != .replies)
        setAccessibilityLabel(message.spoken)
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func uses(_ fresh: Set<String>) -> Bool { row.map { !$0.pictures.isDisjoint(with: fresh) } ?? false }

    override func prepareForReuse() {
        super.prepareForReuse()
        layer?.removeAnimation(forKey: "hover")
        emoji = { _ in nil }
        reactions = []
    }

    // MARK: Drawing

    override var wantsUpdateLayer: Bool { true }

    /// Into memory of its own that is only as large as what is drawn. Left to AppKit, every row would
    /// take the width of the pane, and drawing it on the graphics chip over a hundred megabytes more.
    override func updateLayer() {
        guard let layout = row, let ink, let pictures else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let scale = window?.backingScaleFactor ?? 2
        let place = layout.drawnBounds.intersection(CGRect(origin: .zero, size: CGSize(width: layout.width, height: layout.height))).integral
        sheet.frame = place
        sheet.contentsScale = scale
        func paint(_ area: CGRect, _ pieces: ArraySlice<RowLayout.Piece>, on layer: CALayer) {
            layer.contents = RowCanvas.draw(area, scale: scale) { context in
                let painter = RowPainter(context: context, artwork: artwork, scale: scale, ink: ink, pictures: pictures, emoji: emoji, share: share)
                pieces.forEach(painter.paint)
            }
        }
        // A large empty photo below the words needs only a flat colour. Leave the
        // sheet at full size so the same arrival transition covers both parts.
        if case .image(let id, let box, .fill) = layout.pieces.last,
           box.height >= 120, place.contains(box),
           layout.pieces.dropLast().allSatisfy({ $0.bounds.maxY + 4 <= box.minY }),
           pictures.image(id) == nil {
            let top = CALayer(), tile = CALayer()
            let area = CGRect(x: place.minX, y: place.minY, width: place.width, height: floor(box.minY - place.minY))
            top.frame = CGRect(origin: .zero, size: area.size)
            top.contentsScale = scale
            paint(area, layout.pieces.dropLast(), on: top)
            tile.frame = box.offsetBy(dx: -place.minX, dy: -place.minY)
            tile.backgroundColor = ink[.raised]
            tile.cornerRadius = 14
            sheet.contents = nil
            sheet.sublayers = [top, tile]
        } else {
            if sheet.sublayers != nil { sheet.sublayers = nil }
            paint(place, layout.pieces[...], on: sheet)
        }
        showSkeletons(layout, pictures, isDark: ink.isDark)
        showGround()
    }

    private func showSkeletons(_ layout: RowLayout, _ pictures: Pictures, isDark: Bool) {
        var boxes: [String: CGRect] = [:]
        for case .image(let id, let box, _) in layout.pieces where pictures.isOnItsWay(id) { boxes[id] = box }
        var hasArrived = false
        for (id, skeleton) in skeletons where boxes[id] != skeleton.frame {
            hasArrived = hasArrived || boxes[id] == nil && layout.pictures.contains(id)
            skeleton.removeFromSuperlayer()
            skeletons[id] = nil
        }
        for (id, box) in boxes where skeletons[id] == nil {
            let skeleton = SkeletonLayer(frame: box, corner: 14, isDark: isDark)
            layer?.addSublayer(skeleton)
            skeletons[id] = skeleton
        }
        if hasArrived {
            let fade = CATransition()
            (fade.type, fade.duration) = (.fade, 0.22)
            sheet.add(fade, forKey: "arrived")
        }
    }

    /// The ground under the pointer is a colour behind the drawing, so nothing is drawn again for it.
    private func showGround(animated: Bool = false) {
        // A bubble has a ground of its own.
        let color = isPointed ? ink?[.wash] : isHovered && isAcross ? ink?[.raised] : nil
        guard let layer, layer.backgroundColor != color else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor ?? color?.copy(alpha: 0)
            fade.toValue = color ?? layer.backgroundColor?.copy(alpha: 0)
            fade.duration = Movement.quickDuration
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "hover")
        } else {
            layer.removeAnimation(forKey: "hover")
        }
        layer.backgroundColor = color
        CATransaction.commit()
    }

    /// The table keeps rows it does not need for later. They keep no picture.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return needsDisplay = true }
        // An implicit fade would keep the previous surface alive after the row left the window.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        sheet.removeAllAnimations()
        sheet.contents = nil
        sheet.sublayers = nil
        skeletons.values.forEach { $0.removeFromSuperlayer() }
        skeletons = [:]
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    // MARK: Clicks

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        pressed = row?.target(at: point)?.action
        (began, clicks, origin) = (point, event.clickCount, nil)
        WordSelection.begin(in: nil)
        guard let row, !row.words.isEmpty, let spot = row.spot(at: point) else {
            if pressed == nil { super.mouseDown(with: event) }
            return
        }
        // Two clicks take a word and three a paragraph, beside the words too as long as it is on their line.
        guard clicks > 1, pressed == nil, let range = row.around(spot, isParagraph: clicks > 2) else { return origin = spot...spot }
        (origin, selection) = (range, range)
        WordSelection.begin(in: self)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let row, let origin, selection != nil || hypot(point.x - began.x, point.y - began.y) > 3, let spot = row.spot(at: point) else { return }
        // A link that is dragged over is marked and not opened.
        pressed = nil
        let end = clicks > 1 ? row.around(spot, isParagraph: clicks > 2) ?? spot...spot : spot...spot
        selection = min(origin.lowerBound, end.lowerBound)...max(origin.upperBound, end.upperBound)
        WordSelection.begin(in: self)
    }

    // MARK: Marked words

    var selectedWords: String? {
        guard let row, let selection, selection.lowerBound < selection.upperBound else { return nil }
        let words = row.string(of: selection)
        return words.isEmpty ? nil : words
    }

    func unselect() { (selection, origin) = (nil, nil) }

    private func showSelection() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let row, let selection, let ink else {
            marker?.removeFromSuperlayer()
            marker = nil
            return
        }
        let marker = marker ?? CAShapeLayer()
        if self.marker == nil {
            layer?.insertSublayer(marker, above: sheet)
            self.marker = marker
        }
        let path = CGMutablePath()
        row.boxes(of: selection).forEach { path.addRoundedRect(in: $0, cornerWidth: min(3, $0.width / 2), cornerHeight: 3) }
        marker.path = path
        marker.fillColor = ink[.mark].copy(alpha: 0.32)
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed, row?.target(at: convert(event.locationInWindow, from: nil))?.action == pressed else { return }
        act(pressed)
    }

    override func rightMouseDown(with event: NSEvent) { askedForMenu(convert(event.locationInWindow, from: nil)) }

    override func accessibilityPerformShowMenu() -> Bool {
        askedForMenu(NSPoint(x: 80, y: bounds.midY))
        return true
    }

    override func resetCursorRects() {
        guard !isCovered else { return removeAllToolTips() }
        // AppKit uses the first cursor registered at a point. Links take precedence over words.
        for target in row?.targets ?? [] { addCursorRect(target.box, cursor: .pointingHand) }
        for case .text(let text, let place) in row?.pieces ?? [] where text.isWritten {
            addCursorRect(CGRect(origin: place, size: text.size), cursor: .iBeam)
        }
        removeAllToolTips()
        for target in row?.targets ?? [] where target.hint != nil { addToolTip(target.box, owner: self, userData: nil) }
    }

    /// Asked for when the pointer rests, since macOS does not keep a text it is given.
    func view(_: NSView, stringForToolTip _: NSView.ToolTipTag, point: NSPoint, userData _: UnsafeMutableRawPointer?) -> String {
        row?.target(at: point)?.hint ?? ""
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        row?.targets.compactMap { target in
            let name: String? = switch target.action {
            case .link: "Open link"
            case .thread: "Open thread"
            case .expand: "Show all"
            case .retry: "Try again"
            case .discard: "Delete unsent message"
            case .file(let file): "Open \(file.name)"
            case .play(let file): "Play \(file.name)"
            case .react(let name):
                if let reaction = reactions.first(where: { $0.name == name }) {
                    "React with \(name). \(reaction.participants) reacted."
                } else {
                    "React with \(name)"
                }
            case .chooseReaction: "React"
            case .press(let action): "Press \(action.title)"
            case .choose(let action): "Choose \(action.title)"
            case .person: nil
            }
            return name.map { name in NSAccessibilityCustomAction(name: name) { [weak self] in self?.act(target.action); return true } }
        }
    }
}

/// Paints the pieces of a layout.
@MainActor
private struct RowPainter {
    let context: CGContext
    let artwork: RowArtwork
    let scale: CGFloat
    let ink: Ink
    let pictures: Pictures
    let emoji: @MainActor (String) -> CGImage?
    let share: Double

    /// Fills up as the files go.
    private func ring(in box: CGRect) {
        context.setFillColor(CGColor(gray: 0, alpha: 0.55))
        context.fillEllipse(in: box)
        let width: CGFloat = 3, radius = box.width / 2 - 6
        context.setLineWidth(width)
        context.setLineCap(.round)
        for (part, alpha) in [(1.0, 0.25), (max(0.03, share), 1)] {
            context.setStrokeColor(CGColor(gray: 1, alpha: alpha))
            context.addArc(center: CGPoint(x: box.midX, y: box.midY), radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * part, clockwise: false)
            context.strokePath()
        }
        let words = NSAttributedString(string: "\(Int(share * 100))%", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: box.width * 0.2, weight: .semibold), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])
        let text = TextBox(words, width: 60, lineHeight: 14, mostLines: 1)
        text.draw(at: CGPoint(x: box.midX - text.size.width / 2, y: box.midY - 7), in: context) { _ in nil }
    }

    private func send(_ box: CGRect, number: CGPoint) {
        context.setLineWidth(2.5)
        context.setLineCap(.round)
        for (part, role) in [(1.0, Theme.Role.selected), (max(0.03, share), .mark)] {
            context.setStrokeColor(ink[role])
            context.addArc(center: CGPoint(x: box.midX, y: box.midY), radius: box.width / 2 - 1.25, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * part, clockwise: false)
            context.strokePath()
        }
        paint(.symbol("arrow.up", box.insetBy(dx: box.width * 0.31, dy: box.width * 0.31), .mark))
        let words = NSAttributedString(string: "\(Int(share * 100))%", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold), NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink[.mark]])
        TextBox(words, width: 40, lineHeight: 15, mostLines: 1).draw(at: number, in: context) { _ in nil }
    }

    func paint(_ piece: RowLayout.Piece) {
        switch piece {
        case .text(let text, let place):
            if text.isReactionIcon, let id = text.emoji.first {
                if let image = emoji(id) {
                    text.draw(at: place, in: context) { _ in image }
                } else {
                    paint(.symbol("face.smiling", CGRect(origin: place, size: text.size).insetBy(dx: 2, dy: 2), .secondary))
                }
            } else {
                text.draw(at: place, in: context, emoji: emoji)
            }
        case .box(let box, let corner, let role, let border):
            let path = Self.rounded(box, corner)
            context.setFillColor(ink[role])
            context.addPath(path)
            context.fillPath()
            if let border {
                context.setStrokeColor(ink[border])
                context.setLineWidth(1)
                context.addPath(Self.rounded(box.insetBy(dx: 0.5, dy: 0.5), corner - 0.5))
                context.strokePath()
            }
        case .bubble(let box, let isMine, let tail):
            let shape = Self.bubble(box, tail: tail ? (isMine ? 1 : -1) : 0)
            clipped(to: shape) {
                guard !isMine else {
                    context.setFillColor(ink[.mine])
                    return context.fill(box.insetBy(dx: -RowLayout.tail, dy: 0))
                }
                // Whatever is on the wallpaper stays behind it.
                for role in [Theme.Role.solid, .bubble] {
                    context.setFillColor(role == .solid ? ink[role].copy(alpha: 1) ?? ink[role] : ink[role])
                    context.fill(box.insetBy(dx: -RowLayout.tail, dy: 0))
                }
            }
            if !isMine {
                context.setStrokeColor(ink[.line])
                context.setLineWidth(1)
                context.addPath(shape)
                context.strokePath()
            }
        case .face(let id, let name, let box): face(id, name: name, in: box)
        case .image(let id, let box, let fit):
            clipped(to: Self.rounded(box, 14)) {
                let picture = pictures.image(id)
                if fit == .fill || picture == nil {
                    context.setFillColor(ink[.raised])
                    context.fill(box)
                }
                guard let image = picture else { return }
                let (wide, high) = (box.width / CGFloat(image.width), box.height / CGFloat(image.height))
                let scale = fit == .whole ? min(wide, high) : fit == .top ? wide : max(wide, high)
                let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                context.interpolationQuality = .medium
                context.drawUpright(image, in: CGRect(x: box.midX - size.width / 2, y: fit == .top ? box.minY : box.midY - size.height / 2, width: size.width, height: size.height))
            }
        case .progress(let box): ring(in: box)
        case .sending(let box, let number): send(box, number: number)
        case .symbol(let name, let box, let role):
            artwork.drawSymbol(SignButton.outlined(name, isDark: ink.isDark), box: box, role: role, ink: ink, scale: scale, in: context)
        }
    }

    private func face(_ id: String, name: String, in box: CGRect) {
        // A row begins with a tile, and small ones, such as those of a thread, are round.
        var shape: CGPath { box.width > 30 ? Self.rounded(box, 10) : CGPath(ellipseIn: box, transform: nil) }
        if let picture = pictures.face(id) {
            return clipped(to: shape) {
                context.interpolationQuality = .high
                context.drawUpright(picture, in: box)
            }
        }
        let initials = FaceColors.initials(of: name)
        if let tile = artwork.tile(id: id, initials: initials, box: box, scale: scale, ink: ink) {
            context.drawUpright(tile, in: box)
        } else {
            clipped(to: shape) {
                RowArtwork.draw(id: id, initials: initials, box: box, ink: ink, in: context)
            }
        }
    }

    private func clipped(to path: CGPath, _ draw: () -> Void) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        draw()
        context.restoreGState()
    }

    private static func rounded(_ box: CGRect, _ corner: CGFloat) -> CGPath {
        let corner = max(0, min(corner, box.width / 2, box.height / 2))
        return CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }

    /// `tail` is 1 for one that points to the right, -1 for the left and 0 for none.
    private static func bubble(_ box: CGRect, tail: CGFloat) -> CGPath {
        let body = rounded(box, 15)
        guard tail != 0 else { return body }
        let edge = tail > 0 ? box.maxX : box.minX, foot = box.maxY
        let path = CGMutablePath()
        path.move(to: CGPoint(x: edge, y: foot - 16))
        path.addQuadCurve(to: CGPoint(x: edge + tail * RowLayout.tail, y: foot), control: CGPoint(x: edge + tail * 0.5, y: foot - 3))
        path.addQuadCurve(to: CGPoint(x: edge - tail * 13, y: foot - 1), control: CGPoint(x: edge - tail * 3, y: foot + 1))
        path.closeSubpath()
        return body.union(path)
    }
}

extension MessageRow {
    /// The words of the message, for the clipboard.
    var words: String {
        blocks.map { block in
            switch block.kind {
            case .code(_, let text): text
            case .table(let columns, let cells):
                stride(from: 0, to: cells.count, by: max(1, Int(columns))).map { start in
                    cells[start..<min(start + Int(columns), cells.count)].map { $0.map(\.text).joined() }.joined(separator: "\t")
                }.joined(separator: "\n")
            case .item(let marker, _): "\(marker.isEmpty ? "•" : marker) " + block.spans.map(\.text).joined()
            case .rule: "---"
            default: block.spans.map(\.text).joined()
            }
        }.joined(separator: "\n")
    }

    /// What VoiceOver says.
    var spoken: String {
        switch kind {
        case .new: "New messages"
        case .day, .notice, .replies: words
        case .message:
            ([author, RowMeasure.time(timeMs), words] + files.map { "File \($0.name)" } + (link.map { ["Link to \($0.title.isEmpty ? "a picture" : $0.title)"] } ?? [])
                + reactions.map { "\($0.count) \($0.name)" } + (state == .sending ? ["Sending"] : [])).filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }
}
