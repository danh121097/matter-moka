import ChatBridge
import Foundation
import ImageIO
import Observation

/// A channel or a thread that is open.
@MainActor @Observable
public final class ConversationStore: Identifiable {
    /// The channel, or the first message of the thread.
    public nonisolated let id: String
    public nonisolated let channelID: String
    public nonisolated var isThread: Bool { id != channelID }
    /// The thread's first message for what is written here; empty in a channel.
    public nonisolated var rootID: String { isThread ? id : "" }

    /// The first messages are here, or it is known that there are none.
    public private(set) var isReady = false
    public private(set) var isEmpty = true
    public private(set) var isAtStart = false
    public private(set) var hasFailed = false
    public var draft = "" {
        didSet { if draft != oldValue { draftChanged() } }
    }

    /// The message whose words are in the box instead of a new one.
    public private(set) var editing: MessageRow?
    /// Whether the person hears of new replies; `nil` where there is nothing to follow.
    public private(set) var isFollowing: Bool?
    /// What was being written when an edit began.
    @ObservationIgnored private var held = ""
    /// Edits that were not finished or not taken.
    @ObservationIgnored private let edits: KeptEdits

    /// Files on this Mac that go with the message.
    public var files: [URL] = [] {
        didSet { if files != oldValue { measureFiles() } }
    }

    /// How large they are, read while the person still writes.
    @ObservationIgnored private var measured: [URL: LocalFile] = [:]
    /// What may follow the line that starts with `/`, and that line.
    public private(set) var commands: (line: String, rows: [CommandRow]) = ("", [])

    /// Not observed: a list of thousands is told what changed instead of comparing.
    @ObservationIgnored public private(set) var rows: [MessageRow] = []
    @ObservationIgnored public var changed: ((ListChanges) -> Void)?
    /// How much of a message with files is on the server, by the key of its row.
    @ObservationIgnored public var moved: (String, Double) -> Void = { _, _ in }
    @ObservationIgnored private let workspace: Workspace?
    @ObservationIgnored private var isLoadingOlder = false
    @ObservationIgnored private var seenUntil: Int64 = 0
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var savedDraft = ""
    @ObservationIgnored private var draftRevision: UInt64 = 0
    @ObservationIgnored private var typedAt = Date.distantPast

    init(id: String, channelID: String, workspace: Workspace?, edits: KeptEdits) {
        (self.id, self.channelID, self.workspace, self.edits) = (id, channelID, workspace, edits)
    }

    /// Makes the steps on the list. What was meant for an earlier visit does not fit and is left out.
    func apply(_ changes: ListChanges) {
        guard let new = changes.applied(to: rows, make: \.row) else { return }
        install(new, inserted: changes.inserted.count)
        changed?(changes)
    }

    /// A shelf or a sample comes as complete rows. Only a list already on screen needs steps.
    func replace(with new: [MessageRow]) {
        install(new, inserted: new.count)
        changed?(ListChanges(removed: [], inserted: new.enumerated().map { PlacedRow(index: UInt32($0.offset), row: $0.element) },
                             updated: [], count: UInt32(new.count), startsOver: true))
    }

    private func install(_ new: [MessageRow], inserted: Int) {
        rows = new
        // A large history leaves temporary bridge and layout buffers behind.
        if inserted > 250 { SpareMemory.giveBack() }
        // None of them here says nothing yet: the server is still to be heard.
        if !rows.isEmpty { isReady = true }
        isEmpty = rows.isEmpty
        isLoadingOlder = false
        if isThread {
            let follows = rows.first { $0.kind == .replies }?.replies?.isFollowing
            if follows != isFollowing { isFollowing = follows }
        }
    }

    func history(atStart: Bool, failed: Bool) {
        isAtStart = atStart
        hasFailed = failed
        isLoadingOlder = false
        if atStart || failed { isReady = true }
    }

    /// A draft from another device, unless something is being written here.
    func take(draft text: String, revision: UInt64) {
        guard revision >= draftRevision else { return }
        draftRevision = revision
        if editing != nil {
            if held == savedDraft { (savedDraft, held) = (text, text) }
            return
        }
        guard draft == savedDraft else { return }
        savedDraft = text
        draft = text
    }

    public func loadOlder() {
        guard !isAtStart, !isLoadingOlder, !rows.isEmpty else { return }
        isLoadingOlder = true
        if isThread { workspace?.loadOlderReplies(rootId: id) } else { workspace?.loadOlder(channelId: id) }
    }

    /// The person has seen the messages up to this time.
    public func see(until time: Int64) {
        guard time > seenUntil else { return }
        seenUntil = time
        workspace?.seen(place: id, timeMs: time)
    }

    // MARK: Editing

    /// Puts a message into the box as it was written. What was there waits.
    public func edit(_ row: MessageRow) {
        guard editing?.id != row.id else { return }
        keepEdit()
        if editing == nil {
            saveDraft()
            held = draft
        }
        let text = edits.take(row.id) ?? written(row)
        editing = row
        draft = text
    }

    /// Another message, or another place: what was not finished waits for the next Edit.
    func keepEdit() {
        if let row = editing, draft != written(row) { edits.keep(row.id, draft) }
    }

    /// The person's last message, for the arrow up in an empty box.
    public func editLast() {
        if let row = rows.last(where: { $0.kind == .message && $0.isMine && $0.state == .sent }) { edit(row) }
    }

    public func endEditing() {
        guard editing != nil else { return }
        draft = held
        (editing, held) = (nil, "")
    }

    /// The server did not take an edit. It goes back into the box unless something else is in it.
    func takeBack(edit id: String) -> Bool {
        guard editing == nil, draft.isEmpty, let row = rows.first(where: { $0.id == id }) else { return false }
        edit(row)
        return true
    }

    /// The message with its Markdown, as it was written.
    public func written(_ row: MessageRow) -> String { workspace?.textOf(postId: row.id) ?? row.plain }

    public func follow(_ isFollowing: Bool, _ rootID: String) {
        if rootID == id { self.isFollowing = isFollowing }
        workspace?.follow(rootId: rootID, isFollowing: isFollowing)
    }

    public func send(priority: String = "") {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let row = editing {
            // Without a word there is nothing to change it to; deleting has a command of its own.
            guard !text.isEmpty || !row.files.isEmpty else { return }
            if text != written(row) {
                edits.send(row.id, text)
                workspace?.edit(postId: row.id, text: text)
            }
            return endEditing()
        }
        guard !text.isEmpty || !files.isEmpty else { return }
        if text.hasPrefix("/"), files.isEmpty {
            workspace?.runCommand(channelId: channelID, rootId: rootID, line: text)
        } else {
            _ = workspace?.send(channelId: channelID, rootId: rootID, text: text, priority: priority, files: files.map { measured[$0] ?? Self.measure($0) })
        }
        savedDraft = ""
        draft = ""
        files = []
        commands = ("", [])
        saving?.cancel()
        persistDraft()
    }

    private func measureFiles() {
        measured = measured.filter { files.contains($0.key) }
        for file in files where measured[file] == nil {
            Task {
                let size = await Task.detached(priority: .userInitiated) { Self.measure(file) }.value
                if files.contains(file) { measured[file] = size }
            }
        }
    }

    private nonisolated static func measure(_ file: URL) -> LocalFile {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)
        let about = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
        let (wide, high) = (about?[kCGImagePropertyPixelWidth] as? Int32 ?? 0, about?[kCGImagePropertyPixelHeight] as? Int32 ?? 0)
        // From 5 on a photo lies on its side.
        let isTurned = (about?[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return LocalFile(path: file.path, size: Int64(size), width: isTurned ? high : wide, height: isTurned ? wide : high)
    }

    func sending(_ key: String, _ share: Double) { moved(key, share) }

    public func askForCommands(_ line: String) { workspace?.suggestCommands(channelId: channelID, rootId: rootID, line: line) }
    func take(commands rows: [CommandRow], for line: String) { commands = (line, rows) }
    /// A command that did not run is given back, unless something else is being written.
    func takeBack(_ line: String) -> Bool {
        guard draft.isEmpty else { return false }
        draft = line
        return true
    }

    /// Presses a button of a bot, or chooses in its menu. It rests for a moment, so that a second
    /// click does not order the same thing twice.
    public func press(_ row: MessageRow, _ action: BotAction, option: BotOption? = nil) {
        workspace?.press(postId: row.id, actionId: action.id, option: option?.value, cookie: action.cookie)
        change(action.id, of: row.id) { action in
            action.isDisabled = true
            if let option { action.chosen = option.title }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.change(action.id, of: row.id) { $0.isDisabled = false }
        }
    }

    private func change(_ actionID: String, of rowID: String, _ make: (inout BotAction) -> Void) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        var row = rows[index]
        for card in row.cards.indices { for place in row.cards[card].actions.indices where row.cards[card].actions[place].id == actionID { make(&row.cards[card].actions[place]) } }
        if row != rows[index] { apply(ListChanges(removed: [], inserted: [], updated: [PlacedRow(index: UInt32(index), row: row)], count: UInt32(rows.count), startsOver: false)) }
    }

    public func retry(_ row: MessageRow) { workspace?.retry(pendingId: row.id) }
    public func discard(_ row: MessageRow) { workspace?.discard(pendingId: row.id) }
    public func react(_ row: MessageRow, with name: String) { workspace?.react(postId: row.id, emojiName: name) }
    public func delete(_ row: MessageRow) { workspace?.delete(postId: row.id) }
    public func expand(_ row: MessageRow) { workspace?.expand(postId: row.id) }

    private func draftChanged() {
        guard editing == nil, draft != savedDraft else { return }
        if !draft.isEmpty, Date.now.timeIntervalSince(typedAt) > 4 {
            typedAt = .now
            workspace?.typing(channelId: channelID, rootId: rootID)
        }
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.saveDraft() }
        }
    }

    /// Also when the place is left or the app quits.
    func saveDraft() {
        saving?.cancel()
        guard editing == nil else { return }
        guard draft != savedDraft else { return }
        savedDraft = draft
        persistDraft()
    }

    private func persistDraft() {
        guard let workspace else { return }
        draftRevision = workspace.saveDraft(channelId: channelID, rootId: rootID, text: savedDraft)
    }
}

/// What was written into messages that exist already, by message, while it is not on the server.
@MainActor
final class KeptEdits {
    private var kept: [String: String] = [:]
    /// On the way; the server may refuse it.
    private var sent: [String: String] = [:]

    func keep(_ id: String, _ text: String) {
        // A refusal of an earlier edit must not replace these newer words.
        sent[id] = nil
        kept[id] = text
    }

    func take(_ id: String) -> String? { kept.removeValue(forKey: id) }

    func send(_ id: String, _ text: String) { sent[id] = text }
    func refused(_ id: String) {
        if let text = sent.removeValue(forKey: id) { kept[id] = text }
    }
}

public extension MessageRow {
    /// The words alone, without what they look like.
    var plain: String { blocks.map { $0.spans.map(\.text).joined() }.joined(separator: "\n") }
}
