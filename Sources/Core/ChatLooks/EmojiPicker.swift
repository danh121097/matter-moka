import ChatCore
import DesignSystem
import SwiftUI

/// All emoji by group, a search, the ones used most, and the server's own.
public struct EmojiPicker: View {
    private let store: ChatStore
    private let choose: (EmojiTone, EmojiChoice) -> Void
    private let catalog = EmojiCatalog.shared
    @State private var search = ""
    @State private var pointed: EmojiChoice?
    @FocusState private var isSearching: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, choose: @escaping (EmojiTone, EmojiChoice) -> Void) { (self.store, self.choose) = (store, choose) }

    private static let perLine = 9
    private static let tones = ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]
    private static let cell: CGFloat = 36

    private struct Part: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let lines: [Line]
    }

    /// Lines instead of a grid: a grid of two thousand lays all of them out to know where one is.
    private struct Line: Identifiable {
        let id: String
        let emoji: [EmojiChoice]
    }

    public var body: some View {
        ScrollViewReader { scroll in
            VStack(spacing: 0) {
                if search.isEmpty { tabs(scroll) }
                searchBox
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(search.isEmpty ? parts : found) { part in
                            Text(part.title).font(TypeScale.label).foregroundStyle(theme.color(.secondary))
                                .frame(height: 26, alignment: .bottomLeading).padding(.leading, 7).padding(.bottom, 4).id(part.id)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(part.lines) { line in
                                HStack(spacing: 0) { ForEach(line.emoji, id: \.name) { cell($0) } }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .overlay { if !search.isEmpty, found[0].lines.isEmpty { Text("No emoji by that name").font(TypeScale.body).foregroundStyle(theme.color(.secondary)) } }
                footer
            }
        }
        .frame(width: Self.cell * CGFloat(Self.perLine) + 24, height: 430)
        .task {
            await catalog.load()
            isSearching = true
        }
    }

    private func tabs(_ scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            ForEach(parts) { part in
                SignButton(part.symbol, label: part.title) { withAnimation(Movement.quick) { scroll.scrollTo(part.id, anchor: .top) } }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { theme.color(.line).frame(height: 1) }
    }

    private var searchBox: some View {
        TextField("Search all emoji", text: $search)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .focused($isSearching)
            .onSubmit { if let first = found.first?.lines.first?.emoji.first { pick(first) } }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(theme.color(.raised), in: .rounded(10))
            .overlay { RoundedRectangle.rounded(10).strokeBorder(theme.color(isSearching ? .mark : .line), lineWidth: isSearching ? 2 : 1) }
            .padding(.horizontal, 14)
            .padding(.top, 11)
            .padding(.bottom, 3)
    }

    private func cell(_ choice: EmojiChoice) -> some View {
        Button { pick(choice) } label: {
            Group {
                if let id = choice.id {
                    if let picture = store.pictures.emoji(id) { Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(width: 25, height: 25) } else { Circle().fill(theme.color(.raised)).frame(width: 22, height: 22) }
                } else {
                    Text(catalog.toned(choice).glyph).font(.system(size: 23))
                }
            }
            .frame(width: Self.cell, height: Self.cell)
            .background(theme.color(.selected).opacity(pointed == choice ? 1 : 0), in: .rounded(9))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { if $0 { pointed = choice } else if pointed == choice { pointed = nil } }
        .accessibilityLabel(choice.name.replacing("_", with: " "))
    }

    private var footer: some View {
        HStack {
            Button("Add emoji", action: add).buttonStyle(QuietButtonStyle()).help("Adds pictures to your server, for everybody on it")
            Spacer()
            Text(pointed.map { ":\($0.name):" } ?? "").lineLimit(1).font(TypeScale.detail).foregroundStyle(theme.color(.secondary))
            MenuButton(edge: .top) { [Self.tones.enumerated().map { index, hand in MenuEntry(hand, isChosen: catalog.tone == index) { catalog.tone = index } }] } label: {
                Text("\(Self.tones[min(max(catalog.tone, 0), 5)]) Skin tone").font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
            }
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .overlay(alignment: .top) { theme.color(.line).frame(height: 1) }
    }

    /// Many at once, such as a whole set.
    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .gif, .jpeg]
        panel.message = "Everybody on your server can use these. Each is named after its file."
        panel.prompt = "Add"
        if panel.runModal() == .OK { store.addEmoji(panel.urls) }
    }

    private func pick(_ choice: EmojiChoice) { choose(catalog.use(choice), choice) }

    private var parts: [Part] {
        guard !catalog.groups.isEmpty else { return [] }
        var parts = [part("frequent", "Frequently used", "clock", catalog.frequent(27, server: store.emoji))]
        if !store.emoji.isEmpty { parts.append(part("server", store.teams.first { $0.id == store.team }?.name ?? "From your server", "star", store.emoji)) }
        return parts + catalog.groups.map { group in
            let (title, symbol) = Self.names[group.id] ?? (group.id, "circle")
            return part(group.id, title, symbol, group.emoji)
        }
    }

    private var found: [Part] { [part("found", "Results", "magnifyingglass", catalog.find(search, server: store.emoji))] }

    private func part(_ id: String, _ title: String, _ symbol: String, _ emoji: [EmojiChoice]) -> Part {
        Part(id: id, title: title, symbol: symbol, lines: stride(from: 0, to: emoji.count, by: Self.perLine).map {
            Line(id: "\(id)-\($0)-\(emoji[$0].name)", emoji: Array(emoji[$0..<min($0 + Self.perLine, emoji.count)]))
        })
    }

    private static let names = [
        "smileys-emotion": ("Smileys", "face.smiling"), "people-body": ("People", "figure.wave"), "animals-nature": ("Nature", "leaf"),
        "food-drink": ("Food and drink", "fork.knife"), "travel-places": ("Travel", "airplane"), "activities": ("Activities", "soccerball"),
        "objects": ("Objects", "lightbulb"), "symbols": ("Symbols", "number"), "flags": ("Flags", "flag")
    ]
}
