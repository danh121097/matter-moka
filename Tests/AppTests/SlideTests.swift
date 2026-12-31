import AppKit
import ChatCore
import SwiftUI
import Testing
@testable import ConversationFeature
@testable import DesignSystem
@testable import MatterMoka

@MainActor @Suite(.serialized)
struct SlideTests {
    private let store = ChatStore.sample(messages: 30)
    private let window = NSWindow(contentRect: CGRect(x: -4000, y: 0, width: 1280, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)

    private func start() async throws {
        store.open(channel: "dm-lena")
        store.fill(messages: 30)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ChatScreen(store: store, model: AppModel()))
        window.orderBack(nil)
        try await wait(400)
    }

    private func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    private func all<Kind: NSView>(_: Kind.Type) -> [Kind] {
        func every(_ view: NSView) -> [Kind] { ((view as? Kind).map { [$0] } ?? []) + view.subviews.flatMap(every) }
        return window.contentView.map(every) ?? []
    }

    /// The pane of the thread, which is as wide as a thread is.
    private var thread: SlidingView? { all(SlidingView.self).first { $0.bounds.width == Size.thread && $0.bounds.height > 500 } }

    /// Where a view is on the screen now, with what moves it.
    private func left(_ view: NSView) -> CGFloat {
        guard let layer = view.layer else { return .nan }
        let moved = (layer.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat) ?? 0
        return view.convert(view.bounds, to: nil).minX + moved
    }

    @Test func everythingMovesFromWhereItWasToWhereItEnds() async throws {
        try await start()
        defer { window.close() }
        let list = try #require(all(NSTableView.self).first)
        #expect(list.bounds.width > 1000)
        store.open(thread: "a")
        store.fillThread()
        var seen: [CGFloat] = []
        // Until it has come and gone, however busy the Mac is.
        for _ in 0..<400 where seen.isEmpty || Slide.isOn {
            try await wait(4)
            if let thread, Slide.isOn { seen.append(left(thread.host)) }
        }
        try await wait(200)
        let end = window.frame.width - Size.paneGap - Size.thread
        // With Reduce Motion it stands there at once.
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            #expect(seen.isEmpty)
        } else {
            #expect(seen.count > 3)
            #expect(zip(seen, seen.dropFirst()).allSatisfy { $0 >= $1 - 0.5 }, "it went back: \(seen)")
            #expect(seen.contains { $0 > end + 20 }, "it did not slide: \(seen)")
        }
        #expect(try abs(left(#require(thread).host) - end) < 0.5)
        #expect(abs(list.bounds.width - (1280 - 2 * Size.paneGap - Size.sidebar - Size.thread - 2 * Size.paneGap)) < 1)
        // The parent supplies the whole frame. The thread should not ask for its own size.
        #expect(thread?.host.sizingOptions.isEmpty == true)
        let released = { [weak closed = store.thread] in closed == nil }
        store.closeThread()
        try await wait(700)
        #expect(thread == nil)
        #expect(released())
        #expect(list.bounds.width > 1000 && !Slide.isOn)
    }

    /// The thread behind it has a button for the same key.
    @Test(arguments: [AppModel.Panel.jump, .people]) func escapeClosesThePanelAndNotTheThread(panel: AppModel.Panel) async throws {
        let model = AppModel()
        store.open(channel: "dm-lena")
        store.fill(messages: 5)
        store.open(thread: "a")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ChatScreen(store: store, model: model))
        window.orderBack(nil)
        defer { window.close() }
        model.panel = panel
        try await wait(300)
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        NSApplication.shared.sendEvent(key)
        #expect(model.panel == nil && store.thread != nil)
    }

    @Test func whatIsSwitchedOffStaysSoInsideAPane() async throws {
        final class Seen { var isEnabled: Bool? }
        struct Probe: View {
            let seen: Seen
            @Environment(\.isEnabled) private var isEnabled
            var body: some View { seen.isEnabled = isEnabled; return Color.clear }
        }
        let inside = Seen(), outside = Seen()
        let host = NSHostingView(rootView: HStack { Sliding { Probe(seen: inside).disabled(true) }; Sliding { Probe(seen: outside) }.disabled(true) })
        host.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await wait(100)
        #expect(inside.isEnabled == false && outside.isEnabled == false)
    }

    @Test func fastClicksEndWhereTheLastOneWants() async throws {
        try await start()
        defer { window.close() }
        for pause in [5, 30, 90, 160] {
            store.open(thread: "a")
            try await wait(pause)
            store.closeThread()
            try await wait(pause)
        }
        try await wait(700)
        #expect(thread == nil)
        for pause in [90, 30, 5] {
            store.closeThread()
            try await wait(pause)
            store.open(thread: "b")
            try await wait(pause)
        }
        try await wait(700)
        let pane = try #require(thread)
        #expect(pane.offset == 0 && abs(left(pane.host) - (1280 - Size.paneGap - Size.thread)) < 0.5)
        // Another thread takes its place without a movement.
        store.open(thread: "c")
        try await wait(200)
        #expect(thread?.offset == 0 && all(NSTableView.self).count == 2)
    }
}
