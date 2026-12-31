import AppKit
import ChatCore
import DesignSystem

/// Runs the table of messages: lays rows out ahead of time, keeps the line somebody reads where it
/// is, and stays at the end while they are there.
@MainActor
final class MessageListController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = FloatingScrollView()
    let table = HoverTable()

    /// Whether the newest message is in sight, whenever that changes.
    var endChanged: (Bool) -> Void = { _ in }
    /// Whether messages have gone under what stands above the list.
    var startLeft: (Bool) -> Void = { _ in }
    private var hasLeftStart = false
    let reactions: ReactionHover
    /// The message under the pointer, where it is, and how far down the pointer is.
    var hovered: (MessageRow?, CGRect, CGFloat) -> Void = { _, _, _ in }
    var act: (RowLayout.Action, MessageRow) -> Void = { _, _ in }
    /// A right click, and where in the scroll view.
    var menu: (MessageRow, CGPoint) -> Void = { _, _ in }
    var seen: (Int64) -> Void = { _ in }
    var nearsStart: () -> Void = {}
    var isHidden = false {
        didSet {
            guard oldValue != isHidden else { return }
            if isHidden { reactions.clear() } else { reportSeen() }
        }
    }
    /// A panel stands over the list. What moves the pointer there is not meant for a message.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            if isCovered { reactions.clear() }
            table.enumerateAvailableRowViews { row, _ in (row.view(atColumn: 0) as? MessageRowView)?.isCovered = isCovered }
            // Not while the views are being updated: the bar over the message goes with it.
            DispatchQueue.main.async { [weak self] in self?.hover() }
        }
    }
    var cover = ListCover() { didSet { if cover != oldValue, !rows.isEmpty { heightChanged() } } }

    /// Counts the ways to the end, so that one that was given up does not go on.
    private var rolls = 0
    private var isRolling = false
    /// The message a search stands at.
    private var pointed: String?
    private(set) var rows: [MessageRow] = []
    private(set) var isAtEnd = true
    private var heights: [CGFloat] = []
    private var drawn: RowMeasure?
    /// The other width of a channel with and without a thread beside it.
    private var previous: (measure: RowMeasure, heights: [CGFloat])?
    private var initial: [MessageRow]?
    private var measure: RowMeasure
    private let pictures: Pictures
    private let artwork = RowArtwork()
    /// Layouts of rows that are or were just on screen. The rest is made again when it comes near.
    private let layouts = NSCache<NSString, RowLayout>()
    private var waiting: [ListChanges] = []
    /// Shares storage with the conversation. Only the last queued change can use it.
    private var latest: [MessageRow]?
    private var work: Task<Void, Never>?
    private var hoveredRow = -1
    private var shares: [String: Double] = [:]
    private var player: InlinePlayer?
    /// Nothing floats over a message while they run past: it would lay the pane out for every frame.
    private var isScrolling = false

    init(measure: RowMeasure, pictures: Pictures, reactions: ReactionHover = ReactionHover()) {
        self.reactions = reactions
        (self.measure, self.pictures) = (measure, pictures)
        super.init()
        layouts.countLimit = 128
        let column = NSTableColumn(identifier: .init("message"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = false
        table.focusRingType = .none
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Messages")
        // AppKit follows the visible rect through scrolling and resizing.
        table.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: table))
        table.pointerMoved = { [weak self] in self?.hover(at: $0) }
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        for (name, isStart) in [(NSScrollView.willStartLiveScrollNotification, true), (NSScrollView.didEndLiveScrollNotification, false)] {
            NotificationCenter.default.addObserver(self, selector: isStart ? #selector(scrollStarted) : #selector(scrollEnded), name: name, object: scroll)
        }
        pictures.watchers[ObjectIdentifier(self)] = { [weak self] in self?.redraw(using: $0) }
    }

    func stop() {
        reactions.clear()
        work?.cancel()
        player?.stop()
        pictures.watchers[ObjectIdentifier(self)] = nil
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Files

    /// One at a time: another one takes its place.
    func play(_ file: FileRow, at place: URL) {
        player?.stop()
        player = InlinePlayer(file, at: place)
        guard let row = rows.firstIndex(where: { $0.files.contains(file) }) else { return }
        (table.view(atColumn: 0, row: row, makeIfNecessary: false, in: rows.count) as? MessageRowView)?.host(player)
    }

    func moved(_ key: String, _ share: Double) {
        shares[key] = share
        guard let row = rows.lastIndex(where: { $0.key == key }) else { return }
        (table.view(atColumn: 0, row: row, makeIfNecessary: false, in: rows.count) as? MessageRowView)?.share = share
    }

    /// Goes to a message and marks it. `false` when it is not loaded.
    @discardableResult func point(at id: String?) -> Bool {
        pointed = id
        table.enumerateAvailableRowViews { row, index in
            if index < rows.count { (row.view(atColumn: 0) as? MessageRowView)?.isPointed = rows[index].id == id }
        }
        guard let id else { return true }
        guard let row = rows.first(where: { $0.id == id }) else { return false }
        show(.row(key: row.key, offset: -(scroll.contentView.bounds.height - cover.bottom) / 3))
        return true
    }

    // MARK: Changes

    /// A fresh list supersedes any changes still on the way from an earlier visit.
    func start(with rows: [MessageRow]) {
        reactions.clear()
        guard !rows.isEmpty || !self.rows.isEmpty || work != nil else { return }
        work?.cancel()
        work = nil
        waiting.removeAll()
        latest = nil
        initial = rows
        next()
    }

    func apply(_ changes: ListChanges, rows: [MessageRow]) {
        latest = rows
        waiting.append(changes)
        next()
    }

    /// Keep the input until it commits. A resize can then cancel obsolete work without
    /// dropping a message that arrived while the previous batch was still running.
    private func next() {
        while work == nil {
            if let initial {
                layout(initial, keeping: (initial.count - 48)..<initial.count) { list, result in
                    list.initial = nil
                    // Changing the insets with rows installed lays out the top
                    // of the channel and asks for older posts before we jump.
                    let first = list.rows.isEmpty
                    if first { list.setInsets(free: 0) }
                    list.rows = initial
                    list.previous = nil
                    list.install(result)
                    list.fit(layout: !first)
                    if let new = result.firstUnread {
                        list.move(to: list.table.rect(ofRow: new).minY - list.scroll.contentView.bounds.height / 3)
                    } else {
                        list.show(.end)
                    }
                    list.scrolled()
                }
            } else if !rows.isEmpty, drawn != measure {
                if let previous, previous.measure == measure {
                    resize(RowHeights(values: previous.heights))
                } else {
                    let visible = table.rows(in: table.visibleRect)
                    layout(rows, keeping: (visible.lowerBound - 20)..<(visible.upperBound + 20)) { $0.resize($1) }
                }
            } else if let changes = waiting.first {
                let new = changes.inserted.map(\.row) + changes.updated.map(\.row)
                layout(new, keeping: 0..<min(64, new.count)) { list, result in
                    list.waiting.removeFirst()
                    list.commit(changes, with: result, for: new)
                }
            } else { return }
        }
    }

    private func layout(_ rows: [MessageRow], keeping range: Range<Int>,
                        then commit: @escaping @MainActor (MessageListController, RowHeights) -> Void) {
        let measure = measure
        guard rows.count > 250 else { return commit(self, RowHeights(rows, by: measure, keeping: range)) }
        // Start measuring while the main actor is laying out the other panes.
        work = Task.detached(priority: .userInitiated) { [weak self] in
            guard let result = await RowHeights.measure(rows, by: measure, keeping: range) else { return }
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.work = nil
                commit(self, result)
                self.next()
            }
        }
    }

    private func commit(_ changes: ListChanges, with result: RowHeights, for new: [MessageRow]) {
        let isFirst = changes.startsOver || rows.isEmpty
        let place = isFirst ? .end : readingPlace()
        // applied visits insertions first and updates second, just as they were measured.
        var sizes = result.values.makeIterator()
        let snapshot = waiting.isEmpty ? latest : nil
        if waiting.isEmpty { latest = nil }
        guard let newHeights = changes.applied(to: heights, make: { _ in sizes.next()! }),
              let newRows = snapshot ?? changes.applied(to: rows, make: \.row),
              newRows.count == newHeights.count else { return }
        (rows, heights) = (newRows, newHeights)
        previous = nil
        drawn = measure
        if new.count > result.nearby.count { layouts.removeAllObjects() }
        for (index, layout) in result.nearby { layouts.setObject(layout, forKey: new[index].key as NSString) }
        for change in changes.updated where change.row.state == .sent { shares[change.row.key] = nil }
        if isFirst {
            table.reloadData()
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                table.beginUpdates()
                table.removeRows(at: IndexSet(changes.removed.map(Int.init)))
                table.insertRows(at: IndexSet(changes.inserted.map { Int($0.index) }))
                table.endUpdates()
                let changed = IndexSet(changes.updated.map { Int($0.index) })
                table.noteHeightOfRows(withIndexesChanged: changed)
                table.reloadData(forRowIndexes: changed, columnIndexes: [0])
            }
        }
        fit()
        let hasSent = changes.inserted.contains { $0.row.state == .sending }
        if isFirst, let new = rows.firstIndex(where: { $0.kind == .new }) {
            show(.row(key: rows[new].key, offset: -scroll.contentView.bounds.height / 3))
        } else if hasSent {
            scrollToEnd(isAnimated: true)
        } else if case .end = place, !isFirst, changes.inserted.contains(where: { Int($0.index) == rows.count - 1 }) {
            scrollToEnd(isAnimated: true)
        } else {
            show(place)
        }
        updateVisible(refreshing: !isFirst)
    }

    // MARK: Looks

    func use(_ new: RowMeasure) {
        guard new != measure, new.width > 1 else { return }
        measure = new
        work?.cancel()
        work = nil
        next()
    }

    private func install(_ result: RowHeights) {
        drawn = measure
        heights = result.values
        layouts.removeAllObjects()
        for (index, layout) in result.nearby { layouts.setObject(layout, forKey: rows[index].key as NSString) }
        table.reloadData()
    }

    private func resize(_ result: RowHeights) {
        reactions.clear()
        let place = readingPlace()
        let old = drawn
        if let old { previous = (old, heights) }
        install(result)
        fit()
        show(place)
        table.layoutSubtreeIfNeeded()
        if let old { slide(from: old.width) }
    }

    private func layout(of index: Int) -> RowLayout {
        let key = rows[index].key as NSString
        if let layout = layouts.object(forKey: key) { return layout }
        let layout = (drawn ?? measure).layout(rows[index])
        layouts.setObject(layout, forKey: key)
        return layout
    }

    private func redraw(using fresh: Set<String>) {
        table.enumerateAvailableRowViews { row, _ in
            guard let view = row.view(atColumn: 0) as? MessageRowView, view.uses(fresh) else { return }
            view.needsDisplay = true
        }
    }

    /// Own messages keep to the far side of the pane while it slides, and days to its middle.
    private func slide(from old: CGFloat) {
        guard Slide.isOn, old > 1, measure.style != .rows else { return }
        table.enumerateAvailableRowViews { row, index in
            guard index < rows.count, let view = row.view(atColumn: 0) as? NSView else { return }
            let message = rows[index]
            let share: CGFloat = message.kind == .day ? 0.5 : message.kind == .message && message.isMine && !message.isRoot ? 1 : 0
            Slide.move(view.layer, from: (old - measure.width) * share)
        }
    }

    // MARK: Table

    func numberOfRows(in _: NSTableView) -> Int { rows.count }

    func tableView(_: NSTableView, heightOfRow row: Int) -> CGFloat { max(1, heights[row]) }

    func tableView(_ table: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("message")
        let view: MessageRowView
        if let reused = table.makeView(withIdentifier: id, owner: nil) as? MessageRowView {
            view = reused
        } else {
            view = MessageRowView(frame: .zero)
            view.identifier = id
            view.artwork = artwork
        }
        let message = rows[row]
        view.act = { [weak self] in
            self?.reactions.clear()
            self?.act($0, message)
        }
        view.askedForMenu = { [weak self, weak view] point in
            guard let self, let view else { return }
            reactions.clear()
            menu(message, view.convert(point, to: scroll))
        }
        view.setHovered(row == hoveredRow)
        view.isAcross = measure.style == .rows
        view.isCovered = isCovered
        view.isPointed = message.id == pointed && !message.id.isEmpty
        view.show(layout(of: row), row: message, ink: measure.ink, pictures: pictures)
        view.share = shares[message.key] ?? 0
        view.host(player.flatMap { message.files.contains($0.file) ? $0 : nil })
        return view
    }

    func tableView(_: NSTableView, shouldSelectRow _: Int) -> Bool { false }

    // MARK: Places

    enum Place: Equatable {
        case end
        /// A row, and how far below the top edge it starts.
        case row(key: String, offset: CGFloat)
    }

    func readingPlace() -> Place {
        guard !isAtEnd else { return .end }
        let visible = scroll.contentView.bounds
        let first = table.row(at: CGPoint(x: 1, y: max(0, visible.minY)))
        guard first >= 0, first < rows.count else { return .end }
        // A line between messages goes when what it stands for goes, so a message is the safer hold.
        let hold = rows[first...].firstIndex { $0.kind == .message || $0.kind == .notice } ?? first
        return .row(key: rows[hold].key, offset: visible.minY - table.rect(ofRow: hold).minY)
    }

    func show(_ place: Place) {
        guard case .row(let key, let offset) = place, let index = rows.firstIndex(where: { $0.key == key }) else { return scrollToEnd(isAnimated: false) }
        move(to: table.rect(ofRow: index).minY + offset)
    }

    private var end: CGFloat { max(-scroll.contentInsets.top, table.frame.height + scroll.contentInsets.bottom - scroll.contentView.bounds.height) }

    /// Rolls there from however far away. Of a long way only the first and the last stretch are
    /// rolled: what lies between is left out in the middle, where it goes by too fast to be seen, so
    /// that hundreds of messages are not drawn for nobody.
    func scrollToEnd(isAnimated: Bool) {
        rolls += 1
        isRolling = false
        let start = scroll.contentView.bounds.minY, way = end - start, screen = scroll.contentView.bounds.height
        guard isAnimated, way > 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, scroll.window != nil else { return move(to: end) }
        reactions.clear()
        setAtEnd(true)
        isRolling = true
        let roll = rolls, stretch = min(way / 2, screen * 2.2)
        guard way > screen else { return self.roll(to: end, in: 0.3, .easeOut) { [weak self] in self?.arrived(roll) } }
        // Both halves take as long, so one ends as fast as the other begins.
        self.roll(to: start + stretch, in: 0.24, .easeIn) { [weak self] in
            guard let self, roll == rolls else { return }
            if way > 2 * stretch { move(to: end - stretch) }
            self.roll(to: end, in: 0.3, .easeOut) { [weak self] in self?.arrived(roll) }
        }
    }

    private func roll(to y: CGFloat, in seconds: Double, _ curve: CAMediaTimingFunctionName, done: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            context.timingFunction = CAMediaTimingFunction(name: curve)
            scroll.contentView.animator().setBoundsOrigin(CGPoint(x: 0, y: y))
        } completionHandler: { MainActor.assumeIsolated(done) }
    }

    private func arrived(_ roll: Int) {
        guard roll == rolls else { return }
        isRolling = false
        // A message may have come meanwhile.
        move(to: end)
        scrolled()
    }

    private func move(to y: CGFloat) {
        scroll.contentView.setBoundsOrigin(CGPoint(x: 0, y: max(-scroll.contentInsets.top, min(y, end))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// A short conversation stands at the bottom, above where one writes.
    private func fit(layout: Bool = true) {
        table.sizeToFit()
        if layout { table.layoutSubtreeIfNeeded() }
        setInsets(free: scroll.contentView.bounds.height - table.frame.height - cover.top - cover.bottom - 10)
    }

    private func setInsets(free: CGFloat) {
        let insets = NSEdgeInsets(top: cover.top + max(8, free), left: 0, bottom: cover.bottom + 10, right: 0)
        if scroll.contentInsets.top != insets.top || scroll.contentInsets.bottom != insets.bottom { scroll.contentInsets = insets }
    }

    /// The pane got higher or lower.
    func heightChanged() {
        reactions.clear()
        let place = readingPlace()
        fit()
        show(place)
    }

    // MARK: Scrolling

    @objc private func scrollStarted() {
        // The person takes over, from where it is.
        if isRolling {
            rolls += 1
            isRolling = false
            roll(to: scroll.contentView.bounds.minY, in: 0, .linear) {}
        }
        isScrolling = true
        hover()
    }

    @objc private func scrollEnded() {
        isScrolling = false
        hover()
    }

    @objc private func scrolled() { updateVisible(refreshing: false) }

    private func updateVisible(refreshing: Bool) {
        guard !rows.isEmpty else { return reactions.clear() }
        noticeStart()
        let visible = scroll.contentView.bounds
        guard !isRolling else { return }
        setAtEnd(visible.maxY >= table.frame.height + scroll.contentInsets.bottom - 40)
        if visible.minY < 900 { nearsStart() }
        reportSeen()
        // A same-size edit elsewhere leaves the pointer on the same button.
        if refreshing, reactions.hit != nil {
            hover(at: table.pointer, refreshing: true)
        } else {
            hover()
        }
    }

    private func noticeStart() {
        let now = scroll.contentView.bounds.minY > 1 - scroll.contentInsets.top
        guard now != hasLeftStart else { return }
        hasLeftStart = now
        startLeft(now)
    }

    private func setAtEnd(_ now: Bool) {
        guard now != isAtEnd else { return }
        isAtEnd = now
        endChanged(now)
    }

    /// Only what a person can see counts: a window in front of them.
    func reportSeen() {
        guard let window = scroll.window, window.isKeyWindow, !isHidden, !rows.isEmpty else { return }
        let last = table.row(at: CGPoint(x: 1, y: min(scroll.contentView.bounds.maxY - cover.bottom - 12, table.frame.height - 1)))
        guard last >= 0, last < rows.count else { return }
        seen(rows[last].timeMs)
    }

    private func hover(at location: CGPoint? = nil, refreshing: Bool = false) {
        var row = -1, down: CGFloat = 0
        if table.isPointerInside, !isScrolling, !isHidden, !isCovered, let pointer = location ?? table.window?.mouseLocationOutsideOfEventStream {
            // Not what lies under the glass.
            let y = scroll.convert(pointer, from: nil).y
            down = y
            if y > cover.top, y < scroll.bounds.height - cover.bottom { row = table.row(at: table.convert(pointer, from: nil)) }
        }
        let index = row >= 0 && row < rows.count && rows[row].kind == .message ? row : -1
        if index != hoveredRow {
            let animated = location != nil || !table.isPointerInside
            (table.view(atColumn: 0, row: hoveredRow, makeIfNecessary: false, in: rows.count) as? MessageRowView)?.setHovered(false, animated: animated)
            hoveredRow = index
            (table.view(atColumn: 0, row: index, makeIfNecessary: false, in: rows.count) as? MessageRowView)?.setHovered(true, animated: animated)
        }
        let isBubble = measure.style != .rows
        if index < 0 || isBubble && table.view(atColumn: 0, row: index, makeIfNecessary: false, in: rows.count) == nil {
            reactions.clear()
            return hovered(nil, .zero, 0)
        }
        // As high as the row, and as wide as what is written in it.
        let place = table.convert(table.rect(ofRow: index), to: scroll), layout = layout(of: index)
        let drawn = layout.drawnBounds
        // Only an actual pointer movement can start a preview. Scrolling the
        // table under a resting pointer should never start one.
        if let location, !isRolling, !rows[index].reactions.isEmpty {
            reactions.point(at: scroll.convert(location, from: nil), in: place, layout: layout, row: rows[index], refreshing: refreshing)
        } else {
            reactions.clear()
        }
        hovered(rows[index], CGRect(x: place.minX + drawn.minX, y: place.minY, width: drawn.width, height: place.height), down)
    }
}

private extension NSTableView {
    /// Asking for a row that is not there is a crash, so it is `nil` instead.
    func view(atColumn column: Int, row: Int, makeIfNecessary: Bool, in count: Int) -> NSView? {
        row >= 0 && row < min(count, numberOfRows) ? view(atColumn: column, row: row, makeIfNecessary: makeIfNecessary) : nil
    }
}

/// A table that says when the pointer moves over it.
final class HoverTable: NSTableView {
    var pointerMoved: (CGPoint?) -> Void = { _ in }
    private(set) var pointer: CGPoint?
    var isPointerInside: Bool { pointer != nil }

    /// AppKit draws several screens ahead, each some megabytes. Rows are quick to draw, so less will do.
    override func prepareContent(in rect: NSRect) {
        super.prepareContent(in: rect.intersection(visibleRect.insetBy(dx: 0, dy: -180)))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        pointer = event.locationInWindow
        pointerMoved(pointer)
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        pointerMoved(nil)
    }
}
