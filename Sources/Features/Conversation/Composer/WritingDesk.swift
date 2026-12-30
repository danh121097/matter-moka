import AppKit
import ChatCore
import Observation
import UniformTypeIdentifiers

/// The text view and the buttons around it work on the same text through this.
@MainActor @Observable
final class WritingDesk {
    private(set) var suggestions: [Suggestion] = []
    var chosen = 0
    @ObservationIgnored weak var view: NSTextView?
    @ObservationIgnored private var start: NamedStart?
    /// What Escape closed stays closed until something else is named.
    @ObservationIgnored private var dismissed: NamedStart?
    @ObservationIgnored let store: ChatStore
    @ObservationIgnored let conversation: ConversationStore

    init(store: ChatStore, conversation: ConversationStore) { (self.store, self.conversation) = (store, conversation) }

    func apply(_ mark: Markup.Mark) { change { $0.applying(mark) } }
    func insert(_ text: String) { change { $0.inserting(text) } }

    /// `@` and `/` start a word of their own, or nothing would be offered.
    func begin(_ sign: String) {
        change {
            let before = ($0.text as NSString).substring(to: $0.selection.location)
            return $0.inserting(before.isEmpty || before.last?.isWhitespace == true ? sign : " " + sign)
        }
    }

    /// Ends a word an input method is still composing, so that it goes with the message.
    func finishWord() {
        guard let view, view.hasMarkedText() else { return }
        view.unmarkText()
        view.inputContext?.discardMarkedText()
        conversation.draft = view.string
    }

    /// What was sent must not come back with the next key.
    func clearView() {
        guard let view, conversation.draft.isEmpty, !view.string.isEmpty else { return }
        view.string = ""
        view.undoManager?.removeAllActions()
        view.didChangeText()
    }

    /// Goes through the text view, so that ⌘Z takes it back.
    private func change(_ make: (Markup) -> Markup) {
        guard let view, !view.hasMarkedText() else { return }
        let new = make(Markup(text: view.string, selection: view.selectedRange()))
        let whole = NSRange(location: 0, length: (view.string as NSString).length)
        view.window?.makeFirstResponder(view)
        guard view.shouldChangeText(in: whole, replacementString: new.text) else { return }
        view.replaceCharacters(in: whole, with: new.text)
        view.didChangeText()
        view.setSelectedRange(new.selection)
        look()
    }

    /// Escape ends an edit, and the arrow up in an empty box begins one of the last message.
    func edits(_ command: Selector, isEmpty: Bool) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)) where conversation.editing != nil: conversation.endEditing()
        case #selector(NSResponder.moveUp(_:)) where isEmpty && conversation.editing == nil: conversation.editLast()
        default: return false
        }
        return true
    }

    func focus() { if let view { view.window?.makeFirstResponder(view) } }

    // MARK: Suggestions

    func look() {
        guard let view, !view.hasMarkedText(), view.selectedRange().length == 0,
              let now = NamedStart(in: view.string, caret: view.selectedRange().location), now != dismissed else { return clear() }
        if now != start {
            chosen = 0
            if now.kind == .command { conversation.askForCommands(now.words) }
        }
        start = now
        suggestions = Suggesting.find(now, store: store, conversation: conversation)
    }

    /// `false` when there is nothing to choose, so that the key does what it always does.
    func move(by step: Int) -> Bool {
        guard !suggestions.isEmpty else { return false }
        chosen = (chosen + step + suggestions.count) % suggestions.count
        return true
    }

    func take(_ suggestion: Suggestion? = nil) -> Bool {
        guard let start, let suggestion = suggestion ?? (suggestions.indices.contains(chosen) ? suggestions[chosen] : nil) else { return false }
        // Return on a command that is complete runs it.
        if start.kind == .command, suggestion.text.trimmingCharacters(in: .whitespaces) == start.words { return false }
        if let emoji = suggestion.emoji { _ = EmojiCatalog.shared.use(emoji) }
        change {
            Markup(text: $0.text, selection: start.range).inserting(suggestion.text)
        }
        return true
    }

    func dismiss() -> Bool {
        guard !suggestions.isEmpty else { return false }
        dismissed = start
        clear()
        return true
    }

    private func clear() {
        start = nil
        if !suggestions.isEmpty { suggestions = [] }
    }

    // MARK: Files

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Attach"
        guard let window = view?.window else { return }
        panel.beginSheetModal(for: window) { [weak self] answer in
            if answer == .OK { self?.attach(panel.urls) }
        }
    }

    func attach(_ files: [URL]) {
        // Mattermost takes ten with a message.
        var attached = conversation.files
        for file in files {
            guard attached.count < 10 else { break }
            if !file.hasDirectoryPath, !attached.contains(file) { attached.append(file) }
        }
        conversation.files = attached
        view.map { _ = $0.window?.makeFirstResponder($0) }
    }

    /// `true` when there were files or a picture on it.
    func paste(from board: NSPasteboard) -> Bool {
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            attach(files)
            return true
        }
        guard board.string(forType: .string) == nil, let picture = NSImage(pasteboard: board)?.tiffRepresentation,
              let png = NSBitmapImageRep(data: picture)?.representation(using: .png, properties: [:]) else { return false }
        do {
            attach([try PastedPictures.keep(png)])
        } catch {
            store.told = "The picture could not be kept. Check that the disk has room."
        }
        return true
    }
}
