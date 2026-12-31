import AppKit
import AVKit
import ChatCore
import ChatLooks
import SwiftUI
import Testing
@testable import ConversationFeature

struct WritingTests {
    private func mark(_ mark: Markup.Mark, _ text: String, _ location: Int, _ length: Int = 0) -> Markup {
        Markup(text: text, selection: NSRange(location: location, length: length)).applying(mark)
    }

    @Test func aMarkGoesAroundTheSelectionAndComesOffAgain() {
        let bold = mark(.bold, "chào bạn", 5, 3)
        #expect(bold == Markup(text: "chào **bạn**", selection: NSRange(location: 7, length: 3)))
        #expect(bold.applying(.bold) == Markup(text: "chào bạn", selection: NSRange(location: 5, length: 3)))
    }

    @Test func aListTakesEveryLineOfTheSelection() {
        let list = mark(.numbers, "một\nhai\nba", 1, 5)
        #expect(list.text == "1. một\n2. hai\nba")
        #expect(list.applying(.numbers).text == "một\nhai\nba")
        #expect(mark(.heading(2), "# Tựa", 2).text == "## Tựa")
        #expect(mark(.plain, "## Tựa", 4).text == "Tựa")
    }

    @Test func aLinkSelectsWhatIsMissing() {
        let link = mark(.link, "xem docs", 4, 4)
        #expect(link.text == "xem [docs](https://)")
        #expect((link.text as NSString).substring(with: link.selection) == "https://")
        #expect(mark(.link, "https://x.test", 0, 14).text == "[text](https://x.test)")
    }

    @Test func theKeysOfTheMarksAreToldApart() {
        #expect(Markup.Mark(key: "b", modifiers: .command) == .bold)
        #expect(Markup.Mark(key: "X", modifiers: [.command, .shift]) == .strike)
        #expect(Markup.Mark(key: "x", modifiers: .command) == nil)
    }

    @Test func returnNeverSendsWhileAWordIsComposed() {
        let enter = #selector(NSResponder.insertNewline(_:))
        #expect(ReturnKey.meaning(of: enter, isShift: false, isComposing: false) == .send)
        #expect(ReturnKey.meaning(of: enter, isShift: true, isComposing: false) == .newLine)
        #expect(ReturnKey.meaning(of: enter, isShift: false, isComposing: true) == nil)
    }

    @MainActor @Test func aRepeatedFileKeepsItsFirstPlaceAmongTheAttachments() throws {
        let store = ChatStore.sample(messages: 1), channel = try #require(store.channel)
        let desk = WritingDesk(store: store, conversation: channel)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let first = folder.appending(path: "first.png"), second = folder.appending(path: "second.png")
        desk.attach([first, first, second])
        desk.attach([second, first])
        #expect(channel.files == [first, second])
    }

    @Test func aNameIsNoticedWhereItIsWritten() {
        let start = NamedStart(in: "hỏi @lin", caret: 8)
        #expect(start?.kind == .person && start?.words == "lin" && start?.range == NSRange(location: 4, length: 4))
        #expect(NamedStart(in: "a@b", caret: 3) == nil)
        #expect(NamedStart(in: "10:3", caret: 4) == nil)
        #expect(NamedStart(in: "wow :ta", caret: 7)?.kind == .emoji)
        #expect(NamedStart(in: "/remind me", caret: 10)?.kind == .command)
        #expect(NamedStart(in: "and/or", caret: 6) == nil)
    }

    /// As long as a busy Mac needs, up to a limit, and no longer.
    @MainActor private func until(_ isSo: () -> Bool) async {
        for _ in 0..<150 where !isSo() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Telex holds a word open until it is finished, and undo remembers the text that was there.
    @MainActor @Test func cancellingAnEditInTheMiddleOfAWordBringsTheDraftBack() async throws {
        let store = ChatStore.sample(messages: 40), channel = try #require(store.channel)
        channel.draft = "my draft"
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 500, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Composer(store: store, conversation: channel, placeholder: ""))
        window.orderBack(nil)
        defer { window.close() }
        func find(_ view: NSView) -> NSTextView? { view as? NSTextView ?? view.subviews.lazy.compactMap(find).first }
        await until { window.contentView.flatMap(find)?.string == "my draft" }
        let view = try #require(window.contentView.flatMap(find))
        #expect(view.string == "my draft")
        channel.editLast()
        await until { view.string != "my draft" && view.string == channel.draft }
        #expect(view.string == channel.draft && view.undoManager?.canUndo == false)
        view.insertText(" new", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setMarkedText("vie", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.hasMarkedText())
        channel.endEditing()
        await until { view.string == "my draft" }
        #expect(!view.hasMarkedText())
        #expect(view.string == "my draft" && channel.draft == "my draft")
        #expect(view.undoManager?.canUndo == false)
    }

    @MainActor @Test func aSoundPlaysInItsMessageAndStaysThereWhenOthersArrive() async throws {
        let store = ChatStore.sample(messages: 6), ping = URL(filePath: "/System/Library/Sounds/Ping.aiff")
        var rows = try #require(store.channel).rows.filter { $0.kind == .message }
        let file = FileRow(id: "local:\(ping.path)", name: "Ping.aiff", size: 1000, kind: .sound, width: 0, height: 0)
        rows[2].files = [file]
        let list = MessageListController(measure: RowMeasure(width: 600, style: .rows, ink: Ink(.blue, isDark: true)), pictures: store.pictures)
        list.scroll.frame = CGRect(x: 0, y: 0, width: 600, height: 900)
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 600, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = list.scroll
        window.orderBack(nil)
        defer { list.stop(); window.close() }
        list.start(with: Array(rows.prefix(5)))
        #expect(await InlinePlayer.canPlay(ping))
        #expect(await !InlinePlayer.canPlay(URL(filePath: "/etc/hosts")))
        list.play(file, at: ping)
        func host() -> MessageRowView? {
            func find(_ view: NSView) -> AVPlayerView? { view as? AVPlayerView ?? view.subviews.lazy.compactMap(find).first }
            return find(list.table)?.superview as? MessageRowView
        }
        let first = try #require(host())
        #expect(list.table.row(for: first) == 2)
        list.apply(ListChanges(removed: [], inserted: [PlacedRow(index: 0, row: rows[5])], updated: [], count: 6, startsOver: false), rows: [rows[5]] + rows.prefix(5))
        #expect(host().map(list.table.row) == 3)
    }

    @MainActor @Test func peopleWhoAreHereComeFirst() {
        let store = ChatStore.sample(messages: 1)
        let talks = store.sections.last!.channels.byPresence(store.presences)
        // Lena wrote, Hugo is online, Marco is away and Nina does not want to be disturbed.
        #expect(talks.map(\.name) == ["Lena Hart", "Hugo Martin", "Marco Rossi", "Nina Patel"])
    }

    @Test(arguments: [
        ("ăn", "Đi ăn không? ĂN gì", ["ăn", "ĂN"]), ("an", "banana, An và lan", ["An"]), ("coin*", "Coins and a coin", ["Coins", "coin"]),
        ("from:lena \"xu bạc\" -no", "no xu, bạc", ["xu", "bạc"]), ("a", "aa a", ["a"]), ("", "nothing", [])
    ]) func theWordsOfASearchAreMarked(search: String, text: String, wanted: [String]) {
        let ranges = WordMarks.ranges(of: WordMarks.words(of: search), in: text)
        #expect(ranges.map { (text as NSString).substring(with: $0) } == wanted)
    }

    /// macOS has given no font where it promises one, and Core Text ended the app over it.
    @Test func aTextWithoutAFontIsStillLaidOut() {
        let none = unsafeBitCast(0, to: NSFont.self)
        let text = NSAttributedString(string: "Hello", attributes: [.font: none, TextBox.ground: CGColor(gray: 0, alpha: 1)])
        #expect(TextBox(text, width: 200, lineHeight: 20).size.width > 10)
    }

    @Test func namesAreFoundWithoutMarks() {
        let names = ["Trần Đức", "An Nguyễn", "duc-team", "leadership"]
        #expect(NameSearch.find("duc", in: names, name: \.self) == ["duc-team", "Trần Đức"])
        #expect(NameSearch.find("nguy", in: names, name: \.self) == ["An Nguyễn"])
    }
}
