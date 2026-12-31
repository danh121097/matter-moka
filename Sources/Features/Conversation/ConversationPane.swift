import AppKit
import ChatCore
import ChatLooks
import DesignSystem
import QuickLook
import SwiftUI

/// A channel or a thread: its name, its messages and where one writes.
public struct ConversationPane: View {
    private let store: ChatStore
    private let conversation: ConversationStore
    private let channel: ChannelRow?
    @AppStorage(Preferences.messageLook) private var look = MessageLook.rows
    @AppStorage(Preferences.wallpaper) private var wallpaper = Wallpaper.doodles
    @State private var showsWaiting = false
    @State private var talk = ListTalk()
    @State private var deleting: MessageRow?
    @State private var shown: Person?
    @State private var edited: MessageRow?
    @State private var opener = FileOpener()
    /// How high the box to write in is, with who is typing.
    @State private var writingHeight: CGFloat = 150
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: ChatStore, conversation: ConversationStore, channel: ChannelRow?) {
        (self.store, self.conversation, self.channel) = (store, conversation, channel)
    }

    /// The files, pins or search that stand in the place of the messages.
    private var shelf: ChannelShelf? { conversation.isThread ? nil : store.shelf.flatMap { $0.channelID == conversation.id && $0.tab != .messages ? $0 : nil } }

    /// The message to go to: the one a search stands at, or the one the person came for.
    private var wanted: ChannelShelf.Hit? { conversation.isThread ? nil : store.shelf?.hit ?? store.shelf?.goal }

    private var marks: [String] { conversation.isThread ? [] : WordMarks.words(of: store.shelf?.words ?? "") }

    private var style: MessageStyle {
        look == .rows ? .rows : .bubbles(showsFaces: channel?.kind != .direct)
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            if look == .bubbles { ChatWallpaper(wallpaper) }
            // Messages run under the box below.
            MessageList(conversation: conversation, style: style, pictures: store.pictures, talk: talk, cover: ListCover(bottom: writingHeight), isHidden: shelf != nil, marks: marks)
                .opacity(conversation.isReady ? 1 : 0)
                // After the skeleton has gone, never through it. What was here already is just there.
                .animation(showsWaiting && !reduceMotion ? .easeOut(duration: 0.22).delay(0.12) : nil, value: conversation.isReady)
            Group {
                if showsWaiting, !conversation.isReady { WaitingMessages().transition(.opacity.animation(.easeOut(duration: 0.12))) }
                if conversation.isReady, conversation.isEmpty { empty.transition(.opacity) }
            }
            .task(id: conversation.isReady) {
                // Most conversations are on this Mac and need no skeleton, which would only flash.
                guard !conversation.isReady else { return }
                try? await Task.sleep(for: .milliseconds(120))
                if !Task.isCancelled { showsWaiting = true }
            }
            .padding(.bottom, writingHeight)
            if let row = talk.hovered, row.state == .sent { HoverBar(store: store, row: row, conversation: conversation, talk: talk) { open(row) } }
        }
        .overlay { ReactionPreview(talk: talk, pictures: store.pictures).padding(.bottom, writingHeight) }
        .popover(isPresented: .init { talk.asked != nil } set: { if !$0 { talk.asked = nil } }, attachmentAnchor: .rect(.rect(talk.asked?.place ?? .zero)), arrowEdge: .trailing) {
            if let row = talk.asked?.row { ActionMenu(menu(for: row)) { talk.asked = nil }.environment(\.theme, theme) }
        }
        .popover(isPresented: .init { talk.reacting != nil } set: { if !$0 { talk.reacting = nil } }, attachmentAnchor: .rect(.rect(talk.reacting?.place ?? .zero)), arrowEdge: .top) {
            if let row = talk.reacting?.row { EmojiPicker(store: store) { tone, _ in conversation.react(row, with: tone.name); talk.reacting = nil }.environment(\.theme, theme) }
        }
        .choosesForBots(talk, store: store, conversation: conversation)
        .animation(Movement.quick, value: conversation.isReady)
        .clipped()
        .padding(.top, ConversationHeader.height(isThread: conversation.isThread))
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                TypingLine(names: store.typing[conversation.id] ?? [])
                Composer(store: store, conversation: conversation, placeholder: placeholder)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { writingHeight = $0 }
            .overlay(alignment: .top) { jump.alignmentGuide(.top) { $0[.bottom] } }
        }
        .opacity(shelf == nil ? 1 : 0)
        .allowsHitTesting(shelf == nil)
        .accessibilityHidden(shelf != nil)
        .overlay {
            if let shelf {
                ShelfPage(store: store, shelf: shelf, opener: opener, style: style, marks: marks, act: actBeside, menu: menuBeside)
                    .padding(.top, ConversationHeader.height(isThread: false))
                    .onEscape { shelf.open(.messages) }
                    .transition(.opacity)
            }
        }
        .animation(Movement.quick, value: shelf?.tab)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                ConversationHeader(store: store, conversation: conversation, channel: channel, hasLine: shelf == nil && conversation.isReady && talk.isUnderHeader)
                waitingFile
            }
        }
        .pane()
        .sheet(item: $shown) { PersonCard(store: store, person: $0) }
        .sheet(item: $edited) { VersionsSheet(store: store, row: $0) }
        .quickLookPreview($opener.shown, in: opener.all)
        .onAppear(perform: listen)
        .onDisappear(perform: talk.stopListening)
        .task(id: wanted?.id) { await reveal(wanted) }
        .asks($deleting) { row in
            Question("Delete this message?", "It goes away for everyone and cannot be brought back.", symbol: "trash", action: "Delete") { conversation.delete(row) }
        }
    }

    private var placeholder: String { conversation.isThread ? "Reply…" : "Message \(channel.map { $0.kind == .public || $0.kind == .private ? "#\($0.name)" : $0.name } ?? "")" }

    private var empty: some View {
        VStack(spacing: 6) {
            Text(conversation.hasFailed ? "The messages could not be loaded" : "Nothing here yet").font(TypeScale.title).foregroundStyle(theme.color(.text))
            Text(conversation.hasFailed ? "They come by themselves once the server answers." : "Write the first message.").font(TypeScale.body).foregroundStyle(theme.color(.secondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A click on a file is answered before the file is here.
    private var waitingFile: some View {
        ZStack {
            if let name = opener.waiting {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text(name).font(TypeScale.bodyStrong).lineLimit(1).truncationMode(.middle).foregroundStyle(theme.color(.text))
                }
                .padding(.horizontal, 14).frame(height: 34).frame(maxWidth: 280)
                .fixedSize(horizontal: true, vertical: false)
                .floats(corner: 17)
                .padding(.top, 10)
                .transition(.offset(y: -14).combined(with: .opacity))
            }
        }
        .moves(Movement.morph, value: opener.waiting)
    }

    private var jump: some View {
        ZStack {
            if !talk.isAtEnd {
                Button { talk.jumpToEnd() } label: { Label("Jump to latest", systemImage: "arrow.down").font(TypeScale.bodyStrong).padding(.horizontal, 14).frame(height: 34) }
                    .buttonStyle(.bare)
                    .foregroundStyle(theme.color(.text))
                    .floats(corner: 17)
                    .padding(.bottom, 10)
                    .transition(.offset(y: 14).combined(with: .opacity))
            }
        }
        .moves(Movement.morph, value: talk.isAtEnd)
    }

    // MARK: Clicks in the list

    private func listen() {
        talk.act = { action, row in act(action, row) }
        talk.menu = { row in menu(for: row) }
    }

    private func act(_ action: RowLayout.Action, _ row: MessageRow) {
        switch action {
        case .link(let address): follow(address)
        case .react(let name): conversation.react(row, with: name)
        case .chooseReaction: talk.reacting = talk.pointer.map { (row, $0) }
        case .thread: open(row)
        case .expand: conversation.expand(row)
        case .retry: conversation.retry(row)
        case .discard: conversation.discard(row)
        case .person(let id): shown = store.people[id]
        case .file(let file): opener.open(file, of: row, in: store)
        case .play(let file): opener.play(file, of: row, in: store, on: talk.list)
        case .press(let button): conversation.press(row, button)
        case .choose(let menu): talk.choosing = talk.pointer.map { (row, menu, $0) }
        }
    }

    /// Goes to what a search found. Older messages are loaded until it is there; one that is very old,
    /// or stands in a thread that is not here, is shown in the list of all that were found.
    private func reveal(_ hit: ChannelShelf.Hit?) async {
        guard let hit else { talk.list?.point(at: nil); return }
        for _ in 0..<15 {
            // Rows are laid out a moment after the words they are searched for have changed.
            try? await Task.sleep(for: .milliseconds(30))
            if Task.isCancelled { return }
            if talk.list?.point(at: hit.id) == true || !hit.rootID.isEmpty && talk.list?.point(at: hit.rootID) == true { return await arrive(hit) }
            guard !conversation.isAtStart else { break }
            let before = conversation.rows.count
            conversation.loadOlder()
            for _ in 0..<60 where conversation.rows.count == before && !conversation.isAtStart && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            if conversation.rows.count == before { break }
        }
        guard !Task.isCancelled else { return }
        guard store.shelf?.goal == hit else { store.shelf?.open(.found); return }
        // Too old to scroll to. Its thread has it all the same.
        store.shelf?.reached()
        if store.thread == nil { store.open(thread: hit.rootID.isEmpty ? hit.id : hit.rootID) }
    }

    /// One that a search stands at stays lit. One the person came for is, for a moment.
    private func arrive(_ hit: ChannelShelf.Hit) async {
        guard store.shelf?.goal == hit else { return }
        try? await Task.sleep(for: .seconds(2.5))
        if !Task.isCancelled { store.shelf?.reached() }
    }

    /// Among the pins or what was found, where a click leads to the message itself.
    private func actBeside(_ action: RowLayout.Action, _ row: MessageRow) {
        switch action {
        case .link, .person: act(action, row)
        case .file(let file), .play(let file): opener.open(file, of: row, in: store)
        default: open(row)
        }
    }

    private func menuBeside(_ row: MessageRow) -> [[MenuEntry]] {
        guard row.kind == .message else { return [] }
        // Only what is loaded can be scrolled to.
        let isNear = conversation.rows.contains { $0.key == row.key }
        return [
            (isNear ? [MenuEntry("Show in conversation", "arrow.right.circle") { store.shelf?.open(.messages); talk.list?.point(at: row.id) }] : [])
                + [MenuEntry("Open thread", "arrowshape.turn.up.left") { open(row) }, pin(row), save(row)],
            (row.words.isEmpty ? [] : [MenuEntry("Copy text", "doc.on.doc") { copy(row.words) }]) + [MenuEntry("Copy link", "link") { copy(store.address(of: row)) }]
        ]
    }

    private func pin(_ row: MessageRow) -> MenuEntry { MenuEntry(row.isPinned ? "Unpin" : "Pin", row.isPinned ? "pin.slash" : "pin") { store.setPinned(row, !row.isPinned) } }

    private func save(_ row: MessageRow) -> MenuEntry {
        let isSaved = store.saved.contains(row.id)
        return MenuEntry(isSaved ? "Remove from saved" : "Save for later", isSaved ? "bookmark.slash" : "bookmark") { store.setSaved(row, !isSaved) }
    }

    private func open(_ row: MessageRow) {
        if !conversation.isThread { store.open(thread: row.rootId.isEmpty ? row.id : row.rootId) }
    }

    /// Opens only what a browser or a mail app opens, whatever somebody wrote.
    private func follow(_ address: String) {
        if let name = address.wholeMatch(of: /matter-moka:\/\/channel\/(.+)/)?.1 {
            let channels = store.sections.flatMap(\.channels)
            if let channel = channels.first(where: { $0.shortName == name.lowercased() }) { store.open(channel: channel.id) }
        } else if let name = address.wholeMatch(of: /matter-moka:\/\/user\/(.+)/)?.1.lowercased() {
            shown = store.people.values.first { $0.username.lowercased() == name }
        } else if let url = URL(string: address), ["http", "https", "mailto"].contains(url.scheme?.lowercased()) {
            NSWorkspace.shared.open(url)
        }
    }

    private func menu(for row: MessageRow) -> [[MenuEntry]] {
        guard row.kind == .message else { return [] }
        let isSent = row.state == .sent
        var first: [MenuEntry] = [], files: [MenuEntry] = [], last: [MenuEntry] = []
        if case .failed = row.state { first.append(MenuEntry("Try again", "arrow.clockwise") { conversation.retry(row) }) }
        if isSent, !conversation.isThread { first.append(MenuEntry("Reply in thread", "arrowshape.turn.up.left") { open(row) }) }
        if isSent { first += [pin(row), save(row)] }
        if isSent, row.isMine { first.append(MenuEntry("Edit", "pencil") { conversation.edit(row) }) }
        if row.isEdited, row.isMine { first.append(MenuEntry("See edits", "clock.arrow.circlepath") { edited = row }) }
        if let replies = row.replies {
            first.append(MenuEntry(replies.isFollowing ? "Stop following" : "Follow the thread", replies.isFollowing ? "bell.slash" : "bell") { conversation.follow(!replies.isFollowing, row.id) })
        }
        if isSent { files = row.files.map { file in MenuEntry(row.files.count == 1 ? "Save…" : "Save \(file.name)…", "square.and.arrow.down") { opener.save(file, in: store) } } }
        var copies = [MenuEntry("Copy text", "doc.on.doc") { copy(row.words) }, MenuEntry("Copy as Markdown", "text.badge.star") { copy(conversation.written(row)) }]
        if row.words.isEmpty { copies = [] }
        if let words = WordSelection.words(in: row.key) { copies.insert(MenuEntry("Copy marked words", "selection.pin.in.out") { copy(words) }, at: 0) }
        if isSent { copies.append(MenuEntry("Copy link", "link") { copy(store.address(of: row)) }) }
        if row.isMine { last.append(MenuEntry("Delete…", "trash", isRed: true) { if isSent { deleting = row } else { conversation.discard(row) } }) }
        return [first, files, copies, last]
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

extension MessageRow: Identifiable {}
