import AppKit
import DesignSystem
import SwiftUI

/// Where a message is written: grows with its lines, up to a height, and then scrolls.
struct ComposerField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var isFocused: Bool
    let label: String
    let desk: WritingDesk
    let send: () -> Void
    @Environment(\.theme) private var theme

    static let line: CGFloat = 20
    private static let mostLines: CGFloat = 9

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = WritingView(usingTextLayoutManager: true)
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 14)
        view.textContainerInset = NSSize(width: 0, height: 7)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.isContinuousSpellCheckingEnabled = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = true
        view.setAccessibilityLabel(label)
        view.focusChanged = { [weak coordinator = context.coordinator] in coordinator?.focus($0) }
        view.focusWait = desk.conversation.isThread ? Slide.time : 0
        view.desk = desk
        view.registerForDraggedTypes([.fileURL, .png, .tiff])
        desk.view = view
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        view.textColor = NSColor(theme.color(.text))
        view.insertionPointColor = NSColor(theme.color(.mark))
        // An edit that begins or ends changes the whole text, also in the middle of a word.
        let editing = desk.conversation.editing?.id
        if editing != context.coordinator.editing {
            context.coordinator.editing = editing
            if view.hasMarkedText() {
                // The word that ends here belongs to the text that goes.
                context.coordinator.isReplacing = true
                defer { context.coordinator.isReplacing = false }
                view.unmarkText()
                view.inputContext?.discardMarkedText()
            }
        }
        // While an input method composes a word the text on screen is ahead of the one that is kept.
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            // Its steps are about the text that was there.
            context.coordinator.undo.removeAllActions()
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            context.coordinator.measure(view)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerField
        var editing: String?
        var isReplacing = false
        let undo = UndoManager()

        init(_ parent: ComposerField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard !isReplacing, let view = notification.object as? NSTextView else { return }
            if parent.text != view.string { parent.text = view.string }
            measure(view)
            parent.desk.look()
        }

        func undoManager(for _: NSTextView) -> UndoManager? { undo }

        func textViewDidChangeSelection(_: Notification) { parent.desk.look() }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            if !view.hasMarkedText(), choose(command) || parent.desk.edits(command, isEmpty: view.string.isEmpty) { return true }
            let isShift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            switch ReturnKey.meaning(of: command, isShift: isShift, isComposing: view.hasMarkedText()) {
            case .send: parent.send(); return true
            case .newLine: view.insertNewlineIgnoringFieldEditor(nil); return true
            case .none: return false
            }
        }

        /// The keys that belong to the list of suggestions while it is open.
        private func choose(_ command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)): parent.desk.move(by: -1)
            case #selector(NSResponder.moveDown(_:)): parent.desk.move(by: 1)
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)): parent.desk.take()
            case #selector(NSResponder.cancelOperation(_:)): parent.desk.dismiss()
            default: false
            }
        }

        func measure(_ view: NSTextView) {
            guard let layout = view.textLayoutManager else { return }
            layout.ensureLayout(for: layout.documentRange)
            let wanted = min(max(layout.usageBoundsForTextContainer.height, ComposerField.line), ComposerField.line * ComposerField.mostLines) + 14
            // Not in the middle of an update of the views.
            if abs(wanted - parent.height) > 0.5 { DispatchQueue.main.async { [self] in parent.height = wanted } }
        }

        func focus(_ isFocused: Bool) {
            if parent.isFocused != isFocused { DispatchQueue.main.async { [self] in parent.isFocused = isFocused } }
        }
    }
}

/// What Return does. An input method, such as Telex, uses it to end a word; that must never send.
enum ReturnKey {
    case send, newLine

    static func meaning(of command: Selector, isShift: Bool, isComposing: Bool) -> ReturnKey? {
        guard !isComposing else { return nil }
        return switch command {
        case #selector(NSResponder.insertNewline(_:)): isShift ? .newLine : .send
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)): .newLine
        default: nil
        }
    }
}

private final class WritingView: NSTextView {
    var focusChanged: (Bool) -> Void = { _ in }
    /// The input method and the cursor of macOS take some frames to start, so a thread first slides in.
    var focusWait: Double = 0
    weak var desk: WritingDesk?

    /// Only the box that is being written in answers, not that of the channel beside a thread.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, let mark = Markup.Mark(key: event.charactersIgnoringModifiers ?? "", modifiers: event.modifierFlags) else {
            return super.performKeyEquivalent(with: event)
        }
        desk?.apply(mark)
        return true
    }

    /// The cursor stays here while words of a message are marked, so they are copied from here.
    override func copy(_ sender: Any?) { if selectedRange().length > 0 || !WordSelection.copy() { super.copy(sender) } }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        super.validateUserInterfaceItem(item) || item.action == #selector(copy(_:)) && WordSelection.words != nil
    }

    override func paste(_ sender: Any?) {
        if desk?.paste(from: .general) != true { pasteAsPlainText(sender) }
    }

    override func performDragOperation(_ drag: any NSDraggingInfo) -> Bool { desk?.paste(from: drag.draggingPasteboard) == true || super.performDragOperation(drag) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        let before = window.firstResponder
        DispatchQueue.main.asyncAfter(deadline: .now() + focusWait) { [weak self, weak window] in
            // Whoever has clicked somewhere else meanwhile stays there.
            guard let self, let window, self.window === window, focusWait == 0 || window.firstResponder === before || window.firstResponder === window else { return }
            window.makeFirstResponder(self)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let has = super.becomeFirstResponder()
        if has { focusChanged(true) }
        return has
    }

    override func resignFirstResponder() -> Bool {
        let has = super.resignFirstResponder()
        if has { focusChanged(false) }
        return has
    }
}
