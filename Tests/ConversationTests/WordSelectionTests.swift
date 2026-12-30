import AppKit
import ChatBridge
import DesignSystem
import Testing
@testable import ChatCore
@testable import ConversationFeature

@MainActor
struct WordSelectionTests {
    private let measure = RowMeasure(width: 420, style: .rows, ink: Ink(.blue, isDark: false))

    private func layout(_ blocks: [TextBlock]) -> RowLayout {
        var row = sampleRows(count: 40).first { $0.kind == .message && $0.files.isEmpty }!
        (row.blocks, row.link, row.replies, row.reactions, row.startsGroup) = (blocks, nil, nil, [], true)
        return measure.layout(row)
    }

    private func words(_ text: String, link: String? = nil) -> Span { Span(text: text, bold: false, italic: false, strike: false, code: false, link: link, mention: false, isMe: false, emoji: nil) }
    private func paragraph(_ spans: Span...) -> TextBlock { TextBlock(kind: .paragraph, quote: 0, indent: 0, spans: spans) }

    @Test func whatIsMarkedIsWhatIsCopied() throws {
        let long = "Bản dựng mới mở nhanh hơn hẳn, cuộn cũng mượt, và lần này chữ đủ dài để xuống dòng thứ hai của tin nhắn."
        let layout = layout([paragraph(words(long)), paragraph(words("Dòng cuối"))])
        // Neither the name nor the time can be marked.
        #expect(layout.words.map(\.text.string) == [long, "Dòng cuối"])
        let first = try #require(layout.words.first), last = try #require(layout.words.last)
        let start = try #require(layout.spot(at: CGPoint(x: first.place.x - 50, y: first.place.y + 3)))
        let end = try #require(layout.spot(at: CGPoint(x: 400, y: last.place.y + 400)))
        #expect(layout.string(of: start...end) == long + "\nDòng cuối")
        // Two lines of the first, and the last.
        #expect(layout.boxes(of: start...end).count >= 3)
        #expect(layout.boxes(of: start...end).allSatisfy { $0.maxX <= 421 })
    }

    @Test func twoClicksTakeAWordAndThreeAParagraph() throws {
        let layout = layout([paragraph(words("Chào Lena, "), words("xem ở đây", link: "https://example.com"))])
        let spot = RowLayout.Spot(text: 0, index: 6)
        #expect(layout.string(of: try #require(layout.around(spot, isParagraph: false))) == "Lena")
        #expect(layout.string(of: try #require(layout.around(spot, isParagraph: true))) == "Chào Lena, xem ở đây")
    }

    @Test func draggingMarksAndAnotherMessageTakesOver() throws {
        let layout = layout([paragraph(words("một hai ba"))]), store = ChatStore.sample(messages: 5)
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 420, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let holder = NSView(frame: CGRect(x: 0, y: 0, width: 420, height: 200))
        window.contentView = holder
        let views = (0..<2).map { n in
            let view = MessageRowView(frame: CGRect(x: 0, y: CGFloat(n) * 80, width: 420, height: layout.height))
            holder.addSubview(view)
            var row = sampleRows(count: 40).first { $0.kind == .message }!
            row.key = "k\(n)"
            view.show(layout, row: row, ink: Ink(.blue, isDark: false), pictures: store.pictures)
            return view
        }
        func event(_ type: NSEvent.EventType, _ view: NSView, x: CGFloat) throws -> NSEvent {
            let place = try #require(layout.words.first).place
            return try #require(NSEvent.mouseEvent(with: type, location: view.convert(CGPoint(x: x, y: place.y + 8), to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        for view in views {
            view.mouseDown(with: try event(.leftMouseDown, view, x: 1))
            view.mouseDragged(with: try event(.leftMouseDragged, view, x: 410))
            view.mouseUp(with: try event(.leftMouseUp, view, x: 410))
            #expect(WordSelection.words == "một hai ba" && view.selectedWords == "một hai ba")
        }
        #expect(views[0].selectedWords == nil && WordSelection.words(in: "k1") != nil && WordSelection.words(in: "k0") == nil)
        // A click without dragging takes the marks away.
        views[0].mouseDown(with: try event(.leftMouseDown, views[0], x: 60))
        #expect(WordSelection.words == nil)
    }
}
