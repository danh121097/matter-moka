import AppKit
import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// The threads the person follows, what they saved, or what was found in every channel, in the place
/// of a conversation.
public struct BoardPage: View {
    private let store: ChatStore
    private let board: BoardStore
    @State private var talk = ListTalk()
    @State private var opener = FileOpener()
    @State private var shown: Person?
    @State private var onlyUnread = false
    @State private var isScrolled = false
    @State private var words: String
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme
    @Environment(\.leadingRoom) private var leadingRoom

    public init(store: ChatStore, board: BoardStore) {
        (self.store, self.board) = (store, board)
        _words = State(initialValue: board.words)
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let problem = board.problem {
                    VStack(spacing: 14) {
                        note("wifi.exclamationmark", "That did not work", problem)
                        Button("Try again", action: board.tryAgain).buttonStyle(QuietButtonStyle())
                    }
                } else {
                    switch board.page {
                    case .threads: threads
                    case .saved: messages(nothing: ("bookmark", "Nothing saved yet", "Choose “Save for later” in the menu of a message, and it waits for you here."))
                    case .found where board.words.isEmpty: note("text.magnifyingglass", "Search every channel", "Type what was said. from:name and before:2026-12-01 work too.")
                    case .found: messages(nothing: ("magnifyingglass", "Nothing found", "No message has “\(board.words)” in it."))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .pane()
        .onDisappear(perform: talk.stopListening)
        .sheet(item: $shown) { PersonCard(store: store, person: $0) }
        .quickLookPreview($opener.shown, in: opener.all)
        .popover(isPresented: .init { talk.asked != nil } set: { if !$0 { talk.asked = nil } }, attachmentAnchor: .rect(.rect((talk.asked?.place ?? .zero).offsetBy(dx: 0, dy: Size.header))), arrowEdge: .trailing) {
            if let row = talk.asked?.row { ActionMenu(menu(row)) { talk.asked = nil }.environment(\.theme, theme) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.color(.secondary)).frame(width: 20).accessibilityHidden(true)
            if board.page == .found {
                TextField("", text: $words, prompt: Text("Search every channel"))
                    .textFieldStyle(.plain).font(TypeScale.title).foregroundStyle(theme.color(.text)).focused($isTyping).accessibilityLabel("Search every channel")
                    .onSubmit { board.find(words) }
                    .onAppear { isTyping = true }
                    .onChange(of: board.words) { if board.words != words.trimmingCharacters(in: .whitespacesAndNewlines) { words = board.words } }
                    .task(id: words) {
                        try? await Task.sleep(for: .milliseconds(400))
                        if !Task.isCancelled { board.find(words) }
                    }
                if let count = board.list?.rows.count, count > 0 { Text(count == 1 ? "1 message" : "\(count) messages").font(TypeScale.label).foregroundStyle(theme.color(.secondary)) }
            } else {
                Text(board.page == .threads ? "Threads" : "Saved").font(TypeScale.title).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if board.page == .threads, board.threads?.isEmpty == false {
                    Segments([.init(false, "All"), .init(true, "Unread", count: board.threads?.count { $0.unread > 0 } ?? 0)], selection: $onlyUnread, height: 25)
                    SignButton("checkmark.circle", label: "Mark all as read", action: board.readAll).disabled(board.threads?.contains { $0.unread > 0 } != true)
                }
            }
        }
        .padding(.leading, 18 + leadingRoom).padding(.trailing, 14)
        .frame(height: Size.header)
        .windowGrip()
        .overlay(alignment: .bottom) { HeaderLine(isShown: board.page == .threads ? isScrolled : talk.isUnderHeader) }
    }

    private var symbol: String {
        switch board.page {
        case .threads: "bubble.left.and.bubble.right"
        case .saved: "bookmark"
        case .found: "magnifyingglass"
        }
    }

    // MARK: Threads

    @ViewBuilder private var threads: some View {
        if let all = board.threads {
            let shown = onlyUnread ? all.filter { $0.unread > 0 } : all
            if shown.isEmpty {
                note("bubble.left.and.bubble.right", onlyUnread ? "All read" : "No threads yet", onlyUnread ? "New replies show up here." : "Threads you write in or follow show up here.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(shown, id: \.id) { thread in
                            ThreadLine(store: store, thread: thread, isOpen: store.thread?.id == thread.id) { store.open(thread: thread.id, in: thread.channelId) }
                                .onAppear { if thread.id == shown.last?.id { board.loadMore() } }
                        }
                        if !board.isWhole { ProgressView().controlSize(.small).padding(14).onAppear(perform: board.loadMore) }
                    }
                    .padding(12)
                }
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 1 } action: { isScrolled = $1 }
                .moves(Movement.morph, value: shown.map(\.id))
            }
        } else {
            WaitingMessages()
        }
    }

    // MARK: Messages

    @ViewBuilder private func messages(nothing: (symbol: String, title: String, about: String)) -> some View {
        if let list = board.list {
            if list.isEmpty {
                note(nothing.symbol, nothing.title, nothing.about)
            } else {
                MessageList(conversation: list, style: .rows, pictures: store.pictures, talk: talk, cover: ListCover(), marks: WordMarks.words(of: board.words))
                    .overlay { ReactionPreview(talk: talk, pictures: store.pictures) }
                    .id(ObjectIdentifier(list))
                    .onAppear {
                        talk.act = act
                        talk.menu = menu
                    }
            }
        } else {
            WaitingMessages()
        }
    }

    private func act(_ action: RowLayout.Action, _ row: MessageRow) {
        switch action {
        case .link(let address):
            if let url = URL(string: address), ["http", "https", "mailto"].contains(url.scheme?.lowercased()) { NSWorkspace.shared.open(url) } else { store.go(to: row) }
        case .person(let id): shown = store.people[id]
        case .file(let file), .play(let file): opener.open(file, of: row, in: store)
        default: store.go(to: row)
        }
    }

    private func menu(_ row: MessageRow) -> [[MenuEntry]] {
        guard row.kind == .message else { return [] }
        let isSaved = store.saved.contains(row.id)
        return [
            [MenuEntry("Show in conversation", "arrow.right.circle") { store.go(to: row) },
             MenuEntry("Open thread", "arrowshape.turn.up.left") { store.open(thread: row.rootId.isEmpty ? row.id : row.rootId, in: row.channelId) },
             MenuEntry(isSaved ? "Remove from saved" : "Save for later", isSaved ? "bookmark.slash" : "bookmark") { store.setSaved(row, !isSaved) }],
            [MenuEntry("Copy link", "link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(store.address(of: row), forType: .string)
            }]
        ]
    }

    private func note(_ symbol: String, _ title: String, _ about: String) -> some View { EmptyNote(symbol, title, about) }
}

/// A thread with how it began and what was said last.
private struct ThreadLine: View {
    let store: ChatStore
    let thread: ThreadRow
    let isOpen: Bool
    let open: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Face(id: thread.authorId, name: thread.author, picture: store.pictures.face(thread.authorId), size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(thread.author.isEmpty ? "Thread" : thread.author).font(TypeScale.name).foregroundStyle(theme.color(.text))
                        Text(thread.place).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
                        Spacer(minLength: 6)
                        Text(Date(timeIntervalSince1970: Double(thread.lastMs) / 1000), format: .relative(presentation: .named)).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
                    }
                    .lineLimit(1)
                    Text(thread.first).font(TypeScale.body).foregroundStyle(theme.color(.text)).lineLimit(2).multilineTextAlignment(.leading)
                    if !thread.last.isEmpty {
                        Text("\(Text(thread.lastAuthor).fontWeight(.semibold)): \(thread.last)").font(TypeScale.body).foregroundStyle(theme.color(.secondary)).lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        HStack(spacing: -5) { ForEach(thread.people, id: \.self) { Face(id: $0, name: store.people[$0]?.name ?? "", picture: store.pictures.face($0), size: 18) } }
                        Text(thread.replies == 1 ? "1 reply" : "\(thread.replies) replies").font(TypeScale.label).foregroundStyle(theme.color(.mark))
                        if thread.mentions > 0 { CountBadge(thread.mentions) } else if thread.unread > 0 { Text("\(thread.unread) new").font(TypeScale.label).foregroundStyle(theme.color(.secondary)) }
                    }
                    .padding(.top, 3)
                }
                Circle().fill(theme.color(.mark)).frame(width: 7, height: 7).opacity(thread.unread > 0 ? 1 : 0).padding(.top, 6)
            }
            .padding(12)
            .background(theme.color(isOpen ? .mine : .hover).opacity(isOpen || isHovered ? 1 : 0), in: .rounded(14))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// A page that has nothing to show, and why.
struct EmptyNote: View {
    private let symbol: String, title: String, about: String
    @Environment(\.theme) private var theme

    init(_ symbol: String, _ title: String, _ about: String) { (self.symbol, self.title, self.about) = (symbol, title, about) }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(theme.color(.mark))
                .frame(width: 60, height: 60).background(theme.color(.wash), in: Circle()).padding(.bottom, 6).accessibilityHidden(true)
            Text(title).font(TypeScale.title).foregroundStyle(theme.color(.text))
            Text(about).font(TypeScale.body).foregroundStyle(theme.color(.secondary)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 320)
    }
}
