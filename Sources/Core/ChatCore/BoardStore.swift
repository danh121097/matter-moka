import ChatBridge
import Observation

/// A page of what comes from many channels, in the place of a conversation: the threads the person
/// follows, the messages they saved, or what a search over everything found.
@MainActor @Observable
public final class BoardStore {
    public enum Page: Hashable, Sendable { case threads, saved, found }

    public let page: Page
    /// What is searched for.
    public private(set) var words: String
    /// `nil` until something is known, by this Mac or by the server.
    public private(set) var threads: [ThreadRow]?
    /// There are no more threads than these.
    public private(set) var isWhole = true
    public private(set) var list: ConversationStore?
    /// Why there is nothing to show.
    public private(set) var problem: String?
    @ObservationIgnored private var isLoadingMore = false
    @ObservationIgnored private let workspace: Workspace?

    init(page: Page, words: String, workspace: Workspace?) { (self.page, self.words, self.workspace) = (page, words, workspace) }

    func start() {
        switch page {
        case .threads: workspace?.openThreads()
        case .saved: workspace?.showSaved()
        case .found: if !words.isEmpty { workspace?.findEverywhere(words: words) }
        }
    }

    func leave() { if page == .threads { workspace?.closeThreads() } else { workspace?.closeShelf() } }

    public func find(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard page == .found, text != words else { return }
        (words, list, problem) = (text, nil, nil)
        if text.isEmpty { workspace?.closeShelf() } else { workspace?.findEverywhere(words: text) }
    }

    public func tryAgain() {
        problem = nil
        start()
    }

    public func loadMore() {
        guard page == .threads, !isWhole, !isLoadingMore else { return }
        isLoadingMore = true
        workspace?.loadMoreThreads()
    }

    /// Shown at once; the server's list follows.
    public func readAll() {
        threads = threads?.map { thread in
            var thread = thread
            (thread.unread, thread.mentions) = (0, 0)
            return thread
        }
        workspace?.readAllThreads()
    }

    // MARK: What the core says

    func take(threads new: [ThreadRow], isWhole: Bool, hasAnswered: Bool) {
        guard page == .threads else { return }
        (self.isWhole, isLoadingMore) = (isWhole, false)
        if hasAnswered { problem = nil }
        // This Mac knowing of none says nothing yet.
        if hasAnswered || !new.isEmpty { threads = new }
    }

    func take(_ rows: [MessageRow], kind: ShelfKind, words: String) {
        guard kind == .saved && page == .saved || kind == .everywhere && page == .found && words == self.words else { return }
        (list, problem) = (.of(rows), nil)
    }

    /// One that is not saved any more leaves the page.
    func keep(only saved: Set<String>) {
        guard page == .saved, let rows = list?.rows, rows.contains(where: { !saved.contains($0.id) }) else { return }
        list = .of(rows.filter { saved.contains($0.id) })
    }

    func failed(_ reason: String) {
        isLoadingMore = false
        if threads == nil, list == nil { problem = reason }
    }
}

extension ConversationStore {
    /// Messages that stand somewhere else than in their conversation.
    static func of(_ rows: [MessageRow]) -> ConversationStore {
        let new = ConversationStore(id: "shelf", channelID: "shelf", workspace: nil, edits: KeptEdits())
        new.apply(ListChanges(removed: [], inserted: rows.enumerated().map { PlacedRow(index: UInt32($0.offset), row: $0.element) }, updated: [], count: UInt32(rows.count), startsOver: true))
        return new
    }
}
