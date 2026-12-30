import AppKit
import ChatCore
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

    @Test func olderMessagesDoNotMoveWhatIsRead() {
        let all = Array(rows.filter { $0.kind == .message }.suffix(200))
        let list = list(Array(all.suffix(150)))
        list.show(.row(key: all[90].key, offset: 7))
        let before = list.readingPlace()
        #expect(before == .row(key: all[90].key, offset: 7))
        list.apply(steps(all.prefix(50).enumerated().map { ($0.offset, $0.element) }, count: 200))
        #expect(list.rows.count == 200)
        #expect(list.readingPlace() == before)
    }

    @Test func theEndIsFollowedOnlyByThoseWhoAreThere() {
        let all = Array(rows.filter { $0.kind == .message }.suffix(101))
        let list = list(Array(all.dropLast()))
        #expect(list.isAtEnd)
        list.apply(steps([(100, all[100])], count: 101))
        #expect(list.isAtEnd)
        list.show(.row(key: all[20].key, offset: 0))
        #expect(!list.isAtEnd)
        var another = all[100]
        another.key = "another"
        list.apply(steps([(101, another)], count: 102))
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
        list.apply(ListChanges(removed: [], inserted: [], updated: [.init(index: 60, row: changed)], count: 150, startsOver: false))
        list.use(narrow)
        #expect(list.table.rect(ofRow: 60).height == narrow.layout(changed).height)
    }

    /// A quiet channel while the window is resized and a message arrives.
    @Test func anotherWidthWhileManyRowsAreLaidOut() async throws {
        let all = rows
        #expect(all.count > 250)
        let list = list(all)
        var last = all.last!
        last.key = "another"
        list.apply(steps([(all.count, last)], count: all.count + 1))
        for width in [500, 620, 460] {
            var other = measure
            other.width = CGFloat(width)
            list.use(other)
        }
        for _ in 0..<200 where list.rows.count != all.count + 1 { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(list.rows.count == all.count + 1 && list.table.numberOfRows == all.count + 1)
        list.table.layoutSubtreeIfNeeded()
        var final = measure
        final.width = 460
        for index in [0, 127, 128, 256, all.count] {
            #expect(list.table.rect(ofRow: index).height == final.layout(list.rows[index]).height)
        }
    }

    /// An emoji alone is large as a message, and stays inside its chip as a reaction.
    @Test func anEmojiOfTheServerFitsIntoItsReaction() throws {
        var row = try #require(ChatStore.sample(messages: 3).channel?.rows.first { $0.kind == .message })
        (row.blocks, row.files, row.link, row.replies) = ([], [], nil, nil)
        row.reactions = [EmojiReaction(name: "bufo", glyph: "", emoji: "e1", count: 1, isMine: true, people: ["An"])]
        let layout = RowMeasure(width: 600, style: .rows, ink: Ink(.blue, isDark: true)).layout(row)
        let chip = try #require(layout.targets.first { $0.action == .react("bufo") }).box
        let sign = try #require(layout.pieces.lazy.compactMap { piece -> CGRect? in
            if case .text(let text, let place) = piece, text.emoji == ["e1"] { CGRect(origin: place, size: text.size) } else { nil }
        }.first)
        #expect(chip.contains(sign))
    }

    @Test func aRowKnowsTheEmojiItWaitsFor() {
        var row = rows.last { $0.kind == .message }!
        row.blocks = [TextBlock(kind: .paragraph, quote: 0, indent: 0, spans: [
            Span(text: ":pepe:", bold: false, italic: false, strike: false, code: false, link: nil, mention: false, isMe: false, emoji: "e1")
        ])]
        #expect(measure.layout(row).pictures.contains("e1"))
    }

    @Test(arguments: [MessageStyle.rows, .bubbles(showsFaces: false), .bubbles(showsFaces: true)], [320, 700, 1400])
    func nothingStandsOutsideItsRow(style: MessageStyle, width: CGFloat) {
        let layouts = RowMeasure(width: width, style: style, ink: measure.ink).layouts(rows[...])
        for layout in layouts {
            #expect(layout.height > 0 && layout.height < 6000)
            for target in layout.targets { #expect(CGRect(x: -1, y: -2, width: width + 2, height: layout.height + 4).contains(target.box)) }
        }
    }
}
