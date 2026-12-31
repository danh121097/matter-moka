import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

struct ConversationHeader: View {
    let store: ChatStore
    let conversation: ConversationStore
    let channel: ChannelRow?
    let hasLine: Bool
    @State private var leaving: ChannelRow?
    @Environment(\.theme) private var theme
    @Environment(\.leadingRoom) private var leadingRoom
    @Environment(\.paneWidth) private var paneWidth

    /// In a narrow pane the face stays in sight, and the name goes under it.
    private var searchWidth: CGFloat { min(380, max(180, paneWidth - 90)) }

    static func height(isThread: Bool) -> CGFloat { isThread ? Size.header : Size.header + 38 }

    var body: some View {
        VStack(spacing: 0) {
            Sliding(x: leadingRoom) { line }.frame(height: Size.header)
            if !conversation.isThread, let shelf = store.shelf { ShelfTabs(shelf: shelf).frame(height: 38, alignment: .top).padding(.horizontal, 15) }
        }
            .asksToLeave($leaving, in: store)
            .overlay(alignment: .bottom) { HeaderLine(isShown: hasLine) }
    }

    private var line: some View {
        HStack(spacing: 10) {
            sign
            VStack(alignment: .leading, spacing: 1) {
                Text(conversation.isThread ? "Thread" : channel?.name ?? "").font(TypeScale.title).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                // "5 min ago" moves on with the clock, only for somebody who is not here.
                if isGone {
                    TimelineView(.everyMinute) { about(detail(at: $0.date)) }
                } else {
                    about(detail(at: .now))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if conversation.isThread {
                if let isFollowing = conversation.isFollowing {
                    SignButton(isFollowing ? "bell.fill" : "bell", label: isFollowing ? "Stop following this thread" : "Follow this thread") { conversation.follow(!isFollowing, conversation.id) }
                        .contentTransition(.symbolEffect(.replace))
                }
                SignButton("xmark", label: "Close thread", action: close).keyboardShortcut(.cancelAction)
            } else if let channel {
                // Always as wide as the search gets, so that it can grow without the header being laid out.
                ZStack(alignment: .trailing) {
                    if let shelf = store.shelf, shelf.isSearching {
                        SearchField(shelf: shelf, most: searchWidth)
                    } else {
                        actions(channel).transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: -14)), removal: .opacity.combined(with: .offset(x: -26))))
                    }
                }
                .frame(width: searchWidth, height: 40, alignment: .trailing)
                .moves(Movement.morph, value: store.shelf?.isSearching)
                .slidesWithFarSide()
            }
        }
        .padding(.leading, 18 + leadingRoom)
        .padding(.trailing, 14)
        .frame(height: Size.header)
        .windowGrip()
    }

    private func actions(_ channel: ChannelRow) -> some View {
        let isFavorite = store.sections.first { $0.isFavorites }?.channels.contains { $0.id == channel.id } == true
        return HStack(spacing: 2) {
            SignButton(isFavorite ? "star.fill" : "star", label: isFavorite ? "Remove from Favorites" : "Add to Favorites") { store.setFavorite(channel.id, !isFavorite) }
                .contentTransition(.symbolEffect(.replace))
            SignButton(channel.isMuted ? "bell.slash.fill" : "bell", label: channel.isMuted ? "Unmute" : "Mute") { store.setMuted(channel.id, !channel.isMuted) }
                .contentTransition(.symbolEffect(.replace))
            SignButton("magnifyingglass", label: "Search here (⌘F)") { store.shelf?.search() }.keyboardShortcut("f")
            MenuButton { store.menu(for: channel, isBesideButtons: true) { leaving = channel } } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.color(.secondary)).frame(width: 30, height: 30).contentShape(Circle())
            }
            .accessibilityLabel("More")
        }
    }

    /// Escape first ends an edit, which the person would lose otherwise.
    private func close() {
        if NSApp.currentEvent?.type == .keyDown, let edited = [conversation, store.channel].compactMap(\.self).first(where: { $0.editing != nil }) { return edited.endEditing() }
        store.closeThread()
    }

    @ViewBuilder private var sign: some View {
        if !conversation.isThread, let channel {
            if let person = channel.personId {
                Face(id: person, name: channel.name, picture: store.pictures.face(person), size: 34, sign: theme.sign(of: store.presences[person]))
            } else {
                Image(systemName: channel.kind.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.color(.secondary)).frame(width: 20)
                    .accessibilityHidden(true)
            }
        }
    }

    private var isGone: Bool {
        guard !conversation.isThread, let person = channel?.personId else { return false }
        return store.lastSeen[person] != nil && [.offline, .away].contains(store.presences[person])
    }

    @ViewBuilder private func about(_ words: String) -> some View {
        if !words.isEmpty { Text(words).font(TypeScale.detail).foregroundStyle(theme.color(.secondary)) }
    }

    private func detail(at now: Date) -> String {
        if conversation.isThread { return channel.map { $0.personId == nil ? "#\($0.name)" : $0.name } ?? "" }
        guard let person = channel?.personId else { return channel?.purpose.split(separator: "\n").first.map(String.init) ?? "" }
        let position = store.people[person]?.position ?? ""
        return [store.people[person]?.status.map { $0.glyph.isEmpty ? $0.text : "\($0.glyph) \($0.text)" } ?? "", position, store.presences[person]?.words(lastSeen: store.lastSeen[person], now: now) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Grows out of the magnifying glass in a header. It searches while one types, and the arrows go
/// from one message to the next in the conversation itself.
private struct SearchField: View {
    let shelf: ChannelShelf
    let most: CGFloat
    @State private var words: String
    @State private var isWide = false
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What was searched for from ⌘K stands in it.
    init(shelf: ChannelShelf, most: CGFloat) {
        (self.shelf, self.most) = (shelf, most)
        _words = State(initialValue: shelf.words)
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.color(isTyping ? .mark : .tertiary)).frame(width: 16).accessibilityHidden(true)
            TextField("", text: $words, prompt: Text("Search messages and files"))
                .textFieldStyle(.plain).font(TypeScale.body).foregroundStyle(theme.color(.text)).focused($isTyping).accessibilityLabel("Search in conversation")
                .onKeyPress(.return, phases: .down) { press in
                    shelf.step(press.modifiers.contains(.shift) ? 1 : -1)
                    return .handled
                }
            if let hits = shelf.hits {
                Text(hits.isEmpty ? "None" : "\(shelf.current + 1)/\(hits.count)").font(TypeScale.count).foregroundStyle(theme.color(.secondary)).contentTransition(.numericText()).fixedSize()
                    .accessibilityLabel(hits.isEmpty ? "Nothing found" : "Message \(shelf.current + 1) of \(hits.count)")
                if !hits.isEmpty {
                    HStack(spacing: 0) {
                        SignButton("chevron.up", label: "Older (↩)", size: 22) { shelf.step(-1) }
                        SignButton("chevron.down", label: "Newer (⇧↩)", size: 22) { shelf.step(1) }
                        SignButton("list.bullet", label: shelf.tab == .found ? "Back to the conversation" : "Show as a list", size: 22) { shelf.open(shelf.tab == .found ? .messages : .found) }
                    }
                }
            } else if !shelf.words.isEmpty, shelf.problem == nil {
                ProgressView().controlSize(.small).scaleEffect(0.8)
            }
            SignButton("xmark", label: "Close search (esc)", size: 22, action: close)
        }
        .animation(Movement.quick, value: shelf.hits?.count)
        .animation(Movement.quick, value: shelf.current)
        .padding(.leading, 9).padding(.trailing, 5)
        .opacity(isWide ? 1 : 0.35)
        .frame(width: most, height: 34, alignment: .leading)
        .frame(width: isWide ? most : 34, alignment: .leading)
        .clipShape(Capsule())
        .glassEffect(.regular, in: Capsule())
        .transition(.opacity)
        .onEscape(perform: close)
        .task {
            withAnimation(reduceMotion ? nil : Movement.morph) { isWide = true }
            isTyping = true
        }
        .task(id: words) {
            // A pause in typing, so that not every letter is a question to the server.
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { shelf.find(words) }
        }
    }
}

private extension SearchField {
    /// It goes back into the magnifying glass it came from, and the buttons follow while it does.
    func close() {
        isTyping = false
        guard isWide, !reduceMotion else { return shelf.endSearch() }
        withAnimation(Movement.morph) { isWide = false }
        Task {
            try? await Task.sleep(for: .milliseconds(170))
            shelf.endSearch()
        }
    }
}

/// The conversation of a channel, and what else there is of it.
private struct ShelfTabs: View {
    let shelf: ChannelShelf

    var body: some View {
        Segments([.init(.messages, "Messages", symbol: "bubble.left.fill"), .init(.files, "Files", symbol: "doc.on.doc"), .init(.pins, "Pins", symbol: "pin")]
            + (shelf.tab == .found ? [.init(.found, "Results", symbol: "text.magnifyingglass")] : []),
            selection: .init { shelf.tab } set: { shelf.open($0) }, height: 25)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Appears over a message under the pointer.
struct HoverBar: View {
    let store: ChatStore
    let row: MessageRow
    let conversation: ConversationStore
    let talk: ListTalk
    let reply: () -> Void
    @State private var isChoosing = false
    @State private var isAsking = false
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(EmojiCatalog.shared.quick(4, server: store.emoji), id: \.name) { choice in
                Button { react(choice) } label: {
                    ZStack {
                        if let id = choice.id {
                            if let picture = store.pictures.emoji(id) { Image(decorative: picture, scale: 2).resizable().scaledToFit().frame(width: 20, height: 20) }
                        } else {
                            Text(EmojiCatalog.shared.toned(choice).glyph).font(.system(size: 15))
                        }
                    }
                    .frame(width: Size.signButton, height: Size.signButton)
                    .contentShape(Circle())
                    .hoverPlate(corner: Size.signButton / 2)
                }
                .buttonStyle(.bare)
                .accessibilityLabel("React with \(choice.name)")
            }
            SignButton("face.smiling", label: "More reactions") { isChoosing = true }
                .popover(isPresented: $isChoosing) { EmojiPicker(store: store) { tone, _ in conversation.react(row, with: tone.name); isChoosing = false } }
            if !conversation.isThread { SignButton("arrowshape.turn.up.left", label: "Reply in thread", action: reply) }
            SignButton("ellipsis", label: "More") { isAsking = true }
                .popover(isPresented: $isAsking, arrowEdge: .bottom) { ActionMenu(talk.menu(row)) { isAsking = false }.environment(\.theme, theme) }
        }
        .padding(2)
        .floats(corner: 17)
        .offset(x: left - paneWidth + width, y: talk.barTop)
        .opacity(talk.reactions.isVisible && !talk.isHeld ? 0 : 1)
        .allowsHitTesting(!talk.reactions.isVisible || talk.isHeld)
        .moves(Movement.quick, value: talk.reactions.isVisible)
        .onChange(of: isChoosing || isAsking) { talk.isHeld = isChoosing || isAsking }
        .task { await EmojiCatalog.shared.load() }
    }

    /// Four emoji and the buttons after them.
    private var width: CGFloat { (conversation.isThread ? 6 : 7) * Size.signButton + 4 }
    private var paneWidth: CGFloat { talk.list?.scroll.bounds.width ?? 0 }
    private var left: CGFloat { ListTalk.barLeft(beside: talk.barBeside, bar: width, pane: paneWidth) }

    private func react(_ choice: EmojiChoice) { conversation.react(row, with: EmojiCatalog.shared.use(choice).name) }
}

/// Who is writing, between the messages and the box. It has its room at all times, so nothing jumps.
struct TypingLine: View {
    let names: [String]
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: .leading) {
            if !names.isEmpty {
                HStack(spacing: 8) {
                    TypingDots(size: 5)
                    Text(words).font(TypeScale.label).foregroundStyle(theme.color(.secondary)).lineLimit(1)
                }
                .padding(.horizontal, 10).frame(height: 22)
                .floats(corner: 11)
                .transition(.offset(y: 8).combined(with: .opacity))
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26, alignment: .leading)
        .padding(.horizontal, 20)
        .moves(Movement.morph, value: names)
    }

    private var words: String {
        switch names.count {
        case 0: " "
        case 1: "\(names[0]) is typing…"
        case 2: "\(names[0]) and \(names[1]) are typing…"
        default: "Several people are typing…"
        }
    }
}

/// Stands where the messages will, until they are here.
struct WaitingMessages: View {
    /// How long the name and the lines are, as shares of the pane. As uneven as people write.
    private static let shapes: [(name: CGFloat, lines: [CGFloat])] = [
        (96, [0.62]), (124, [0.78, 0.44]), (84, [0.35]), (110, [0.7, 0.82, 0.3]), (96, [0.5]), (132, [0.66, 0.24]), (88, [0.4]), (116, [0.74, 0.52])
    ]

    var body: some View {
        // As many as fit, from below, where the newest message will be.
        GeometryReader { space in
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(Self.shapes.enumerated()), id: \.offset) { _, shape in
                    HStack(alignment: .top, spacing: 12) {
                        Skeleton(corner: 10).frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 9) {
                            Skeleton(corner: 5.5).frame(width: shape.name, height: 11)
                            ForEach(Array(shape.lines.enumerated()), id: \.offset) { _, share in
                                Skeleton(corner: 5.5).frame(width: max(40, (space.size.width - 90) * share), height: 11)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .padding(20)
            .frame(width: space.size.width, height: space.size.height, alignment: .bottomLeading)
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Loading messages")
    }
}
