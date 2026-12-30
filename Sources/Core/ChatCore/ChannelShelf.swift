import ChatBridge
import Foundation
import Observation

/// What there is of a channel besides its conversation: its files, its pinned messages, and a search
/// in it. Nothing is asked for before somebody opens it.
@MainActor @Observable
public final class ChannelShelf {
    public enum Tab: Hashable, Sendable { case messages, files, pins, found }

    public let channelID: String
    public private(set) var tab = Tab.messages
    /// `nil` until the server has answered.
    public private(set) var files: [SharedFile]?
    /// The messages of the open tab, drawn as those of a conversation are.
    public private(set) var list: ConversationStore?
    /// Why the open tab has nothing to show.
    public private(set) var problem: String?

    /// A search goes on in the conversation itself; `found` lists the same messages as a tab.
    public private(set) var isSearching = false
    /// What was searched for last.
    public private(set) var words = ""
    /// A message in which something was found, by its words or by the name of a file.
    public struct Hit: Equatable, Sendable {
        public let id: String
        public let rootID: String
        let timeMs: Int64
    }

    /// What was found, oldest first; `nil` until there is an answer.
    public private(set) var hits: [Hit]?
    /// The files whose names have the words in them, newest first.
    public private(set) var foundFiles: [SharedFile] = []
    /// A message the person wants to see where it stands, coming from somewhere else.
    public internal(set) var goal: Hit?
    @ObservationIgnored private var foundRows: [MessageRow]?
    @ObservationIgnored private var hasStepped = false
    /// Which of them the person looks at.
    public private(set) var current = 0
    @ObservationIgnored private let workspace: Workspace?

    init(channelID: String, workspace: Workspace?) { (self.channelID, self.workspace) = (channelID, workspace) }

    public func open(_ new: Tab) {
        guard new != tab else { return }
        tab = new
        problem = nil
        switch new {
        case .messages: list = nil
        case .files:
            endSearch()
            workspace?.loadFiles(channelId: channelID)
        case .pins:
            endSearch()
            workspace?.showPins(channelId: channelID)
        case .found: list = foundRows.map(ConversationStore.of)
        }
    }

    // MARK: Searching

    public func search() {
        if tab != .messages { open(.messages) }
        isSearching = true
        // Names of files are compared here, which needs all of them.
        if files == nil { workspace?.loadFiles(channelId: channelID) }
    }

    /// The conversation stays where it is.
    public func endSearch() {
        list = nil
        guard isSearching else { return }
        (isSearching, words, problem) = (false, "", nil)
        forget()
        if tab == .found { tab = .messages }
        workspace?.closeShelf()
    }

    public func find(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSearching, text != words else { return }
        (words, problem) = (text, nil)
        forget()
        gather()
        if tab == .found { list = nil }
        if text.isEmpty { workspace?.closeShelf() } else { workspace?.findIn(channelId: channelID, words: text) }
    }

    /// The message the person looks at now.
    public var hit: Hit? { hits.flatMap { $0.indices.contains(current) ? $0[current] : nil } }

    /// To an older one with -1, to a newer one with 1, and around at the ends.
    public func step(_ way: Int) {
        guard let count = hits?.count, count > 0 else { return }
        hasStepped = true
        current = (current + way + count) % count
    }

    private func forget() { (hits, foundRows, foundFiles, current, hasStepped) = (nil, nil, [], 0, false) }

    /// Messages come from the server, names of files from here, and either may be first.
    private func gather() {
        let old = hit?.id, wanted = words.split(whereSeparator: \.isWhitespace)
        foundFiles = wanted.isEmpty ? [] : (files ?? []).filter { shared in wanted.allSatisfy { shared.file.name.withPlainD.localizedStandardContains(String($0).withPlainD) } }
        guard foundRows != nil || !foundFiles.isEmpty else { return }
        var new = (foundRows ?? []).map { Hit(id: $0.id, rootID: $0.rootId, timeMs: $0.timeMs) }
        for file in foundFiles where !new.contains(where: { $0.id == file.postId }) { new.append(Hit(id: file.postId, rootID: "", timeMs: file.timeMs)) }
        new.sort { $0.timeMs < $1.timeMs }
        hits = new
        // The newest, unless the person has gone to another one.
        current = (hasStepped ? new.firstIndex { $0.id == old } : nil) ?? max(0, new.count - 1)
    }

    /// The person has seen it.
    public func reached() { goal = nil }

    // MARK: What the core says

    func leave() { if isSearching || tab == .pins { workspace?.closeShelf() } }

    func take(_ rows: [MessageRow], kind: ShelfKind, words: String) {
        // Late answers belong to what is not open any more.
        switch kind {
        case .pins where tab == .pins: (list, problem) = (ConversationStore.of(rows), nil)
        case .found where isSearching && words == self.words:
            // Names that come later bring the same messages again.
            foundRows = rows.filter { $0.kind == .message }
            gather()
            problem = nil
            if tab == .found { list = foundRows.map(ConversationStore.of) }
        default: break
        }
    }

    func take(_ files: [SharedFile]) {
        (self.files, problem) = (files, tab == .files ? nil : problem)
        if isSearching { gather() }
    }

    func failed(_ page: Page, _ reason: String) {
        if page == .pins && tab == .pins || page == .files && tab == .files || page == .found && isSearching { problem = reason }
    }
}

public extension String {
    /// Comparing without accents takes them off every letter but this one, which people leave out as
    /// they leave out the others. As long as it was.
    var withPlainD: String { replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D") }
}
