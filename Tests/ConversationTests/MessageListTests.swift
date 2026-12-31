import AppKit
@testable import ChatCore
import DesignSystem
import Testing
@testable import ConversationFeature

@MainActor
struct MessageListTests {
    private let measure = RowMeasure(width: 700, style: .rows, ink: Ink(.blue, isDark: false))
    private let store = ChatStore.sample(messages: 300)
    private var rows: [MessageRow] { store.channel!.rows }

    private func list(_ rows: [MessageRow]) -> MessageListController {
        let list = MessageListController(measure: measure, pictures: store.pictures)
        list.scroll.frame = CGRect(x: 0, y: 0, width: 700, height: 500)
        list.start(with: rows)
        return list
    }

    private func steps(_ inserted: [(Int, MessageRow)], count: Int) -> ListChanges {
        ListChanges(removed: [], inserted: inserted.map { PlacedRow(index: UInt32($0.0), row: $0.1) }, updated: [], count: UInt32(count), startsOver: false)
    }

    @Test func openingAtUnreadMessagesDoesNotAskForOlderPagesAtTheTop() throws {
        var all = Array(rows.suffix(200))
        let unread = all.remove(at: try #require(all.firstIndex { $0.kind == .new }))
        // Far enough from both ends that the scroll position isn't clamped.
        let marker = all.count / 2
        all.insert(unread, at: marker)
        let list = MessageListController(measure: measure, pictures: store.pictures)
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: measure.width, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = list.scroll
        window.orderBack(nil)
        defer { list.stop(); window.close() }
        list.cover = ListCover(top: 58, bottom: 140)
        var asked = false
        list.nearsStart = { asked = true }
        list.start(with: all)
        #expect(!asked)
        #expect(list.scroll.contentInsets.top >= list.cover.top)
        #expect(list.scroll.contentInsets.bottom >= list.cover.bottom)
        let y = list.table.rect(ofRow: marker).minY - list.table.visibleRect.minY
        #expect(abs(y - list.scroll.contentView.bounds.height / 3) < 1)
        list.show(.row(key: all[0].key, offset: 0))
        #expect(asked)
    }

    @Test func olderMessagesDoNotMoveWhatIsRead() {
        let all = Array(rows.filter { $0.kind == .message }.suffix(200))
        let list = list(Array(all.suffix(150)))
        list.show(.row(key: all[90].key, offset: 7))
        let before = list.readingPlace()
        #expect(before == .row(key: all[90].key, offset: 7))
        list.apply(steps(all.prefix(50).enumerated().map { ($0.offset, $0.element) }, count: 200), rows: all)
        #expect(list.rows.count == 200)
        #expect(list.readingPlace() == before)
    }

    @Test func theEndIsFollowedOnlyByThoseWhoAreThere() {
        let all = Array(rows.filter { $0.kind == .message }.suffix(101))
        let list = list(Array(all.dropLast()))
        #expect(list.isAtEnd)
        list.apply(steps([(100, all[100])], count: 101), rows: all)
        #expect(list.isAtEnd)
        list.show(.row(key: all[20].key, offset: 0))
        #expect(!list.isAtEnd)
        var another = all[100]
        another.key = "another"
        list.apply(steps([(101, another)], count: 102), rows: all + [another])
        #expect(!list.isAtEnd && list.readingPlace() == .row(key: all[20].key, offset: 0))
    }

    @Test(.enabled(if: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "nothing rolls with Reduce Motion")) func theWayToTheEndIsRolledFromFarAway() async {
        let all = Array(rows.filter { $0.kind == .message }.suffix(250)), list = list(all)
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 700, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = list.scroll
        window.orderBack(nil)
        defer { window.close() }
        list.show(.row(key: all[5].key, offset: 0))
        #expect(!list.isAtEnd)
        var places = [list.scroll.contentView.bounds.minY], left = false
        list.scrollToEnd(isAnimated: true)
        func gap() -> CGFloat { abs(list.table.convert(list.table.rect(ofRow: all.count - 1), to: list.scroll).maxY - 490) }
        for _ in 0..<300 where gap() >= 2 {
            try? await Task.sleep(for: .milliseconds(10))
            places.append(list.scroll.contentView.bounds.minY)
            left = left || !list.isAtEnd
        }
        #expect(list.isAtEnd && !left)
        #expect(gap() < 2)
        // On the way, and never back.
        #expect(Set(places).count > 6 && zip(places, places.dropFirst()).allSatisfy { $0 <= $1 + 0.5 }, "\(places)")
    }

    /// With a mouse, or by its setting, macOS gives every list a bar that takes room of its own.
    @Test func aScrollBarTakesNothingFromTheMessages() {
        let list = list(Array(rows.suffix(100)))
        list.scroll.scrollerStyle = .legacy
        list.scroll.tile()
        #expect(list.scroll.contentView.bounds.width == list.scroll.bounds.width)
    }

    @Test func theBarStandsCloseToTheWords() {
        func left(_ from: CGFloat, _ to: CGFloat, pane: CGFloat = 1000) -> CGFloat { ListTalk.barLeft(beside: CGRect(x: from, y: 0, width: to - from, height: 40), bar: 214, pane: pane) }
        #expect(left(16, 420) == 434)
        #expect(left(16, 120) == 300)
        // No room behind long words, and none beyond the pane.
        #expect(left(16, 960) == 764 && left(16, 300, pane: 380) == 144)
        // Before one's own bubble.
        #expect(left(700, 980) == 476)
    }

    private func display(_ row: MessageRow) -> (NSWindow, MessageRowView, RowLayout) {
        let layout = measure.layout(row)
        let view = MessageRowView(frame: CGRect(x: 0, y: 0, width: measure.width, height: layout.height))
        let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        view.show(layout, row: row, ink: measure.ink, pictures: store.pictures)
        return (window, view, layout)
    }

    @Test func aPendingPhotoNeedsNoFullSizeDrawingUntilItArrives() throws {
        var row = try #require(rows.first { $0.kind == .message && !$0.blocks.isEmpty })
        let file = FileRow(id: "photo", name: "photo.jpg", size: 1000, kind: .image, width: 840, height: 476)
        (row.files, row.replies, row.link, row.reactions, row.startsGroup) = ([file], nil, nil, [], true)
        let (window, view, layout) = display(row)
        defer { window.close() }
        let box = try #require(layout.targets.first { $0.action == .file(file) }?.box)
        view.updateLayer()
        #expect(store.pictures.isOnItsWay(file.id))
        let sheet = try #require(view.layer?.sublayers?.first)
        #expect(sheet.contents == nil)
        let tile = try #require(sheet.sublayers?.first { $0.backgroundColor != nil })
        #expect(sheet.convert(tile.frame, to: view.layer).integral == box.integral)
        let image = try #require(NSImage(size: NSSize(width: 2, height: 2), flipped: false) { _ in true }
            .cgImage(forProposedRect: nil, context: nil, hints: nil))
        store.pictures.take([.init(file.id, image)])
        view.updateLayer()
        #expect(sheet.contents != nil)
        #expect(tile.superlayer == nil)
        #expect(sheet.animationKeys()?.isEmpty == false)
    }

    @Test func leavingTheWindowReleasesTheRowDrawing() throws {
        let row = try #require(rows.first { $0.kind == .message })
        let (window, view, _) = display(row)
        defer { window.close() }
        view.updateLayer()
        let drawing = try #require(view.layer?.sublayers?.first { $0.contents != nil })
        // The image arrived just as the row was leaving the window.
        let fade = CATransition()
        fade.duration = 0.22
        drawing.add(fade, forKey: "arrived")
        try #require(drawing.animationKeys()?.isEmpty == false)
        view.removeFromSuperview()
        #expect(drawing.contents == nil)
        #expect((drawing.animationKeys() ?? []).isEmpty)
    }

    @Test func aPressBelongsToTheMessageWhereItStarted() throws {
        var row = try #require(rows.first { $0.kind == .message })
        row.state = .failed(reason: "Offline")
        let (window, view, layout) = display(row)
        defer { window.close() }
        let target = try #require(layout.targets.first { $0.action == .discard })
        let point = view.convert(CGPoint(x: target.box.midX, y: target.box.midY), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        var actions: [RowLayout.Action] = []
        view.act = { actions.append($0) }
        view.mouseDown(with: try event(.leftMouseDown))
        (row.key, row.id) = ("another", "another")
        view.show(layout, row: row, ink: measure.ink, pictures: store.pictures)
        view.mouseUp(with: try event(.leftMouseUp))
        #expect(actions.isEmpty)
        view.mouseDown(with: try event(.leftMouseDown))
        view.show(layout, row: row, ink: measure.ink, pictures: store.pictures)
        view.mouseUp(with: try event(.leftMouseUp))
        #expect(actions == [.discard])
    }

    @Test func nothingBehindAPanelAnswersThePointer() async {
        let list = list(Array(rows.suffix(30)))
        var last: MessageRow?? = .none
        list.hovered = { row, _, _ in last = .some(row) }
        list.isCovered = true
        try? await Task.sleep(for: .milliseconds(30))
        #expect(last == .some(nil))
        let view = list.table.view(atColumn: 0, row: 29, makeIfNecessary: true) as? MessageRowView
        #expect(view?.isCovered == true)
        list.isCovered = false
        #expect(view?.isCovered == false)
    }

    /// It stood at the top of a message that filled the pane, far from the pointer.
    @Test func theBarOverALongMessageComesWithThePointer() {
        let long = CGRect(x: 0, y: -400, width: 700, height: 1200), short = CGRect(x: 0, y: 200, width: 700, height: 50)
        let there = ListTalk.barTop(from: nil, over: long, pointer: 450)
        #expect(there == 394)
        // It waits for the pointer that comes to it.
        #expect(ListTalk.barTop(from: there, over: long, pointer: 410) == there && ListTalk.barTop(from: there, over: long, pointer: 480) == there)
        #expect(ListTalk.barTop(from: nil, over: short, pointer: 240) == 186)
    }

    @Test func theLastMessageRestsAboveWhatCoversTheList() {
        let list = list(Array(rows.suffix(100)))
        list.cover = ListCover(top: 58, bottom: 140)
        #expect(list.isAtEnd)
        let last = list.table.convert(list.table.rect(ofRow: 99), to: list.scroll)
        #expect(abs(last.maxY - (500 - 140 - 10)) < 1)
        // One that grows moves the messages up with it.
        list.cover.bottom = 200
        #expect(abs(list.table.convert(list.table.rect(ofRow: 99), to: list.scroll).maxY - 290) < 1)
    }

    @Test func anotherWidthKeepsThePlace() {
        let all = Array(rows.filter { $0.kind == .message }.suffix(150))
        let list = list(all)
        list.show(.row(key: all[60].key, offset: 0))
        var narrow = measure
        narrow.width = 460
        list.scroll.frame.size.width = 460
        list.use(narrow)
        #expect(list.readingPlace() == .row(key: all[60].key, offset: 0))
        list.use(measure)
        #expect(list.readingPlace() == .row(key: all[60].key, offset: 0))
        // The remembered heights belong to the old text.
        var changed = all[60]
        changed.blocks = []
        var edited = all
        edited[60] = changed
        list.apply(ListChanges(removed: [], inserted: [], updated: [.init(index: 60, row: changed)], count: 150, startsOver: false), rows: edited)
        list.use(narrow)
        #expect(list.table.rect(ofRow: 60).height == narrow.layout(changed).height)
    }

    /// Two messages arrive while the channel is being resized.
    @Test(.timeLimit(.minutes(1))) func anotherWidthWhileManyRowsAreLaidOut() async throws {
        let all = rows
        try #require(all.filter { $0.kind == .message }.map(\.id) == (0..<300).map { "sample-\($0)" })
        let list = list(all)
        var last = all.last!
        last.key = "another"
        list.apply(steps([(all.count, last)], count: all.count + 1), rows: all + [last])
        var next = last
        next.key = "next"
        list.apply(steps([(all.count + 1, next)], count: all.count + 2), rows: all + [last, next])
        for width in [500, 620, 460] {
            var other = measure
            other.width = CGFloat(width)
            list.use(other)
        }
        // Both single-row changes commit in the same main actor turn as the initial layout.
        while list.rows.isEmpty {
            try Task.checkCancellation()
            await Task.yield()
        }
        try #require(list.rows.count == all.count + 2)
        try #require(list.table.numberOfRows == list.rows.count)
        #expect(list.rows == all + [last, next])
        list.table.layoutSubtreeIfNeeded()
        var final = measure
        final.width = 460
        for index in [0, 127, 128, 256, all.count, all.count + 1] {
            #expect(list.table.rect(ofRow: index).height == final.layout(list.rows[index]).height)
        }
    }

    /// An emoji alone is large as a message, and stays inside its chip as a reaction.
    @Test func anEmojiOfTheServerFitsIntoItsReaction() throws {
        var row = try #require(ChatStore.sample(messages: 3).channel?.rows.first { $0.kind == .message })
        (row.blocks, row.files, row.link, row.replies) = ([], [], nil, nil)
        row.reactions = [EmojiReaction(name: "bufo", glyph: "", emoji: "e1", count: 1, isMine: true, people: ["An"])]
        let layout = RowMeasure(width: 600, style: .rows, ink: Ink(.blue, isDark: true)).layout(row)
        let target = try #require(layout.targets.first { $0.action == .react("bufo") })
        let chip = target.box
        // The reaction card must not compete with a second macOS tooltip.
        #expect(target.hint == nil)
        #expect(layout.targets.first { $0.action == .chooseReaction }?.hint == "React")
        let sign = try #require(layout.pieces.lazy.compactMap { piece -> CGRect? in
            if case .text(let text, let place) = piece, text.emoji == ["e1"] { CGRect(origin: place, size: text.size) } else { nil }
        }.first)
        #expect(chip.contains(sign))
    }

    @Test(.timeLimit(.minutes(1)), arguments: [MessageStyle.rows, .bubbles(showsFaces: false)])
    func hoveringAReactionTracksItsButtonAndEndsWithTheList(style: MessageStyle) async throws {
        var row = try #require(rows.first { $0.kind == .message })
        (row.files, row.link, row.replies, row.isMine) = ([], nil, nil, true)
        row.reactions = [
            EmojiReaction(name: "wave", glyph: "👋", emoji: nil, count: 2, isMine: false, people: ["An"]),
            EmojiReaction(name: "bufo", glyph: "", emoji: "e1", count: 3, isMine: true, people: [])
        ]
        let size = RowMeasure(width: 380, style: style, ink: measure.ink)
        let list = MessageListController(measure: size, pictures: store.pictures)
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: size.width, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = list.scroll
        window.orderBack(nil)
        defer { window.close() }
        var other = row
        other.key = "other"
        list.start(with: [row, other])
        list.table.layoutSubtreeIfNeeded()
        // A layout pass should keep the tracking area under a resting pointer.
        list.table.updateTrackingAreas()
        let area = try #require(list.table.trackingAreas.first { $0.owner === list.table && $0.options.contains(.mouseMoved) })
        list.table.updateTrackingAreas()
        #expect(list.table.trackingAreas.contains { $0 === area })
        let layout = size.layout(row)
        let view = try #require(list.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? MessageRowView)
        func hover(_ action: RowLayout.Action) throws -> CGRect {
            let box = try #require(layout.targets.first { $0.action == action }).box
            let point = view.convert(CGPoint(x: box.midX, y: box.midY), to: nil)
            list.table.mouseMoved(with: try #require(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0,
                                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
            return view.convert(box, to: list.scroll)
        }
        for reaction in row.reactions {
            let expected = try hover(.react(reaction.name))
            #expect(list.reactions.hit?.box == expected)
            #expect(list.reactions.hit?.reaction == reaction)
        }
        #expect(list.reactions.hit?.reaction.participants == "3 people")
        #expect(!list.reactions.isVisible)
        for await visible in Observations({ list.reactions.isVisible }) where visible { break }
        #expect(list.reactions.isVisible && list.reactions.hit?.reaction.name == "bufo")
        // Updating another message must not dismiss this preview.
        other.isEdited.toggle()
        list.apply(ListChanges(removed: [], inserted: [], updated: [.init(index: 1, row: other)], count: 2, startsOver: false), rows: [row, other])
        #expect(list.reactions.isVisible && list.reactions.hit?.reaction.name == "bufo")
        #expect(view.accessibilityCustomActions()?.contains { $0.name.contains("An") } == true)
        _ = try hover(.react("wave"))
        #expect(list.reactions.isVisible && list.reactions.hit?.reaction.name == "wave")
        _ = try hover(.chooseReaction)
        #expect(list.reactions.hit == nil)
        _ = try hover(.react("wave"))
        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: list.scroll)
        #expect(list.reactions.hit == nil)
        _ = try hover(.react("bufo"))
        #expect(list.reactions.hit == nil)
        NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: list.scroll)
        _ = try hover(.react("bufo"))
        #expect(list.reactions.hit != nil)
        list.isCovered = true
        #expect(list.reactions.hit == nil && !list.reactions.isVisible)
        list.stop()
    }

    @Test func aRowKnowsTheEmojiItWaitsFor() {
        var row = rows.last { $0.kind == .message }!
        row.blocks = [TextBlock(kind: .paragraph, quote: 0, indent: 0, spans: [
            Span(text: ":pepe:", bold: false, italic: false, strike: false, code: false, link: nil, mention: false, isMe: false, emoji: "e1")
        ])]
        #expect(measure.layout(row).pictures.contains("e1"))
    }

    @Test(arguments: [MessageStyle.rows, .bubbles(showsFaces: false), .bubbles(showsFaces: true)], [320, 700, 1400])
    func nothingStandsOutsideItsRow(style: MessageStyle, width: CGFloat) async throws {
        let measure = RowMeasure(width: width, style: style, ink: measure.ink)
        let heights = try #require(await RowHeights.measure(rows, by: measure, keeping: 121..<144))
        #expect(heights.nearby.map(\.0) == Array(121..<144))
        #expect(heights.values.count == rows.count)
        for (row, height) in zip(rows, heights.values) {
            let layout = measure.layout(row)
            #expect(height == layout.height)
            #expect(layout.height > 0 && layout.height < 6000)
            for target in layout.targets { #expect(CGRect(x: -1, y: -2, width: width + 2, height: layout.height + 4).contains(target.box)) }
        }
    }
}
