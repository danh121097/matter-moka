import AppKit
import ChatCore
import DesignSystem
import SwiftUI

/// What stands over the list at both ends. Messages run under it and come to rest beside it.
struct ListCover: Equatable {
    var top: CGFloat = 0
    var bottom: CGFloat = 0
}

/// The messages of a conversation.
struct MessageList: NSViewRepresentable {
    let conversation: ConversationStore
    let style: MessageStyle
    let pictures: Pictures
    /// What the list tells the pane around it.
    let talk: ListTalk
    let cover: ListCover
    /// Something else stands in its place. It keeps where it is, and nothing counts as read.
    var isHidden = false
    var marks: [String] = []
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isCovered) private var isCovered

    func makeCoordinator() -> MessageListController {
        MessageListController(measure: RowMeasure(width: 0, style: style, ink: Ink(theme, isDark: scheme == .dark), marks: marks), pictures: pictures, reactions: talk.reactions)
    }

    func makeNSView(context: Context) -> ListHost {
        let list = context.coordinator
        talk.list = list
        list.endChanged = { [weak talk] in talk?.isAtEnd = $0 }
        list.startLeft = { [weak talk] in talk?.isUnderHeader = $0 }
        list.hovered = { [weak talk] row, place, down in talk?.hover(row, at: place, pointer: down) }
        list.nearsStart = { [weak conversation] in conversation?.loadOlder() }
        list.seen = { [weak conversation] in conversation?.see(until: $0) }
        list.act = { [weak talk] in talk?.act($0, $1) }
        list.menu = { [weak talk] row, point in
            if let talk, !talk.menu(row).isEmpty { talk.asked = (row, CGRect(origin: point, size: CGSize(width: 1, height: 1))) }
        }
        let host = ListHost(list: list)
        // The width is not known before the first layout, and nothing is laid out twice.
        host.start = { [weak conversation, weak list] in
            guard let conversation, let list else { return }
            list.start(with: conversation.rows)
            conversation.changed = { [weak list, weak conversation] changes in
                guard let conversation else { return }
                if changes.startsOver { list?.start(with: conversation.rows) }
                else { list?.apply(changes, rows: conversation.rows) }
            }
            conversation.moved = { [weak list] in list?.moved($0, $1) }
        }
        return host
    }

    func updateNSView(_ host: ListHost, context: Context) {
        context.coordinator.isHidden = isHidden
        context.coordinator.isCovered = isCovered
        host.show(style, Ink(theme, isDark: scheme == .dark), cover, marks)
    }

    static func dismantleNSView(_: ListHost, coordinator: MessageListController) { coordinator.stop() }
}

/// Tells the list how much room it has.
final class ListHost: NSView {
    var start: () -> Void = {}
    private var look: (style: MessageStyle, ink: Ink, marks: [String])?
    private let list: MessageListController
    private var hasStarted = false
    private var keyWatch: NSObjectProtocol?
    private var resignWatch: NSObjectProtocol?

    init(list: MessageListController) {
        self.list = list
        super.init(frame: .zero)
        addSubview(list.scroll)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func show(_ style: MessageStyle, _ ink: Ink, _ cover: ListCover, _ marks: [String]) {
        look = (style, ink, marks)
        list.cover = cover
        update()
    }

    override func layout() {
        super.layout()
        update()
    }

    private func update() {
        guard let look, bounds.width > 1 else { return }
        let isHeight = list.scroll.frame.height != bounds.height
        if list.scroll.frame != bounds { list.scroll.frame = bounds }
        list.use(RowMeasure(width: bounds.width, style: look.style, ink: look.ink, marks: look.marks))
        if isHeight, hasStarted { list.heightChanged() }
        if !hasStarted {
            hasStarted = true
            start()
        }
    }

    /// Coming back to the window means seeing what is in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        list.reactions.clear()
        resignWatch.map(NotificationCenter.default.removeObserver)
        resignWatch = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.list.reactions.clear() }
            }
        }
        keyWatch.map(NotificationCenter.default.removeObserver)
        keyWatch = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.list.reportSeen() }
            }
        }
    }
}
