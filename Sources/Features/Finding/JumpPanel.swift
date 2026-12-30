import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Something the panel can do besides going somewhere.
public struct JumpCommand: Identifiable {
    public let id: String
    let symbol: String
    let run: () -> Void

    /// `title` is also what it is found by.
    public init(_ title: String, symbol: String, run: @escaping () -> Void) { (id, self.symbol, self.run) = (title, symbol, run) }
}

/// ⌘K: one box over everything, for channels, people, commands and messages. It shows the latest
/// places until something is typed. Tab goes into a place, and then what is typed is searched there.
public struct JumpPanel: View {
    private let store: ChatStore
    private let commands: [JumpCommand]
    private let close: () -> Void
    @State private var words = ""
    @State private var chosen = 0
    /// The place whose messages are searched.
    @State private var scope: ChannelRow?
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, commands: [JumpCommand], close: @escaping () -> Void) {
        (self.store, self.commands, self.close) = (store, commands, close)
    }

    /// Opens with something typed already.
    init(store: ChatStore, commands: [JumpCommand], words: String, close: @escaping () -> Void) {
        self.init(store: store, commands: commands, close: close)
        _words = State(initialValue: words)
    }

    private static let latest = 6

    public var body: some View {
        let results = results
        FloatingBox(close: close) {
            box(results)
            theme.color(.line).frame(height: 1)
            if !results.isEmpty || !words.isEmpty { list(results) }
            hints
        }
        .moves(Movement.morph, value: scope?.id)
        .takesCursor($isTyping)
        .onChange(of: words) { chosen = 0 }
    }

    private func box(_ results: [Result]) -> some View {
        HStack(spacing: 14) {
            if let scope {
                Button { self.scope = nil } label: {
                    HStack(spacing: 7) {
                        PlaceSign(row: scope, store: store, size: 22)
                        Text(scope.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text)).lineLimit(1).frame(maxWidth: 160)
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.color(.secondary))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, 6).padding(.trailing, 10).frame(height: 32).background(theme.color(.mine), in: Capsule())
                }
                .buttonStyle(.bare).help("Search everywhere").transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                Logo(size: 28)
            }
            TextField("", text: $words, prompt: Text(scope == nil ? "Search people, channels, messages…" : "What was said?"))
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .foregroundStyle(theme.color(.text))
                .focused($isTyping)
                .accessibilityLabel("Search")
                .onSubmit { if results.indices.contains(chosen) { results[chosen].run() } }
                .onKeyPress(.downArrow) { move(1, in: results) }
                .onKeyPress(.upArrow) { move(-1, in: results) }
                .onKeyPress(.tab) {
                    guard scope == nil, results.indices.contains(chosen), case .place(let row) = results[chosen].kind else { return .handled }
                    (scope, words) = (row, "")
                    return .handled
                }
                .onKeyPress(.delete) {
                    guard words.isEmpty, scope != nil else { return .ignored }
                    scope = nil
                    return .handled
                }
        }
        .padding(.horizontal, 20)
        .frame(height: 66)
    }

    private func move(_ step: Int, in results: [Result]) -> KeyPress.Result {
        if !results.isEmpty { chosen = (chosen + step + results.count) % results.count }
        return .handled
    }

    /// What the keys do now.
    private var hints: some View {
        HStack(spacing: 14) {
            hint("↑↓", "Choose")
            hint("↩", scope == nil ? "Open" : "Search")
            hint(scope == nil ? "⇥" : "⌫", scope == nil ? "Search inside" : "Everywhere")
            Spacer(minLength: 0)
            hint("esc", "Close")
        }
        .padding(.horizontal, 20)
        .frame(height: 38)
        .overlay(alignment: .top) { theme.color(.line).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func hint(_ key: String, _ words: String) -> some View {
        HStack(spacing: 6) {
            Key(key)
            Text(words).font(TypeScale.detail).foregroundStyle(theme.color(.secondary))
        }
    }

    private func list(_ results: [Result]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                        if index == 0 || results[index - 1].group != result.group {
                            Text(result.group).font(TypeScale.label).foregroundStyle(theme.color(.tertiary)).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                        }
                        line(result, isChosen: index == chosen).id(result.id).onHover { if $0 { chosen = index } }
                    }
                    if results.isEmpty, scope == nil { Text("Nothing by that name").font(TypeScale.body).foregroundStyle(theme.color(.secondary)).frame(maxWidth: .infinity).padding(28) }
                }
                .padding(8)
            }
            .frame(maxHeight: 400)
            .fixedSize(horizontal: false, vertical: true)
            .scrollIndicators(.never)
            .onChange(of: chosen) { if results.indices.contains(chosen) { scroll.scrollTo(results[chosen].id) } }
        }
    }

    private func line(_ result: Result, isChosen: Bool) -> some View {
        Button(action: result.run) {
            HStack(spacing: 12) {
                Group {
                    switch result.kind {
                    case .place(let row): PlaceSign(row: row, store: store, size: 26)
                    case .person(let person): Face(id: person.id, name: person.name, picture: store.pictures.face(person.id), size: 26, sign: theme.sign(of: store.presences[person.id]))
                    case .command(let symbol): Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.color(.secondary)).frame(width: 26, height: 26).background(theme.color(.raised), in: .rounded(8))
                    }
                }
                Text(result.title).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.color(.text))
                Text(result.detail).font(TypeScale.body).foregroundStyle(theme.color(.tertiary))
                Spacer(minLength: 0)
                if let number = result.number { Key("⌘\(number)") }
                if isChosen { Key("↩") }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(theme.color(.selected).opacity(isChosen ? 1 : 0), in: .rounded(12))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .keyboardShortcut(result.number.map { KeyboardShortcut(KeyEquivalent(Character("\($0)")), modifiers: .command) })
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    // MARK: What is found

    private struct Result: Identifiable {
        enum Kind { case place(ChannelRow), person(Person), command(String) }

        let id: String
        let group: String
        let title: String
        let detail: String
        let kind: Kind
        /// Goes there with ⌘ and this.
        var number: Int?
        let run: () -> Void
    }

    private func find(in row: ChannelRow) -> Result {
        Result(id: "find-\(row.id)", group: "Messages", title: "Find “\(words)”", detail: "in \(row.name)", kind: .command("text.magnifyingglass")) {
            close()
            store.find(words, in: row.id)
        }
    }

    private var findEverywhere: Result {
        Result(id: "find-everywhere", group: "Messages", title: "Find “\(words)”", detail: "in every channel", kind: .command("text.magnifyingglass")) {
            close()
            store.open(board: .found, words: words)
        }
    }

    private func result(_ row: ChannelRow, group: String, number: Int? = nil) -> Result {
        Result(id: row.id, group: group, title: row.name, detail: row.personId.flatMap { store.people[$0]?.username }.map { "@\($0)" } ?? "", kind: .place(row), number: number) { go(row) }
    }

    private func go(_ row: ChannelRow) {
        close()
        store.open(channel: row.id)
    }

    private var results: [Result] {
        let isBlank = words.allSatisfy(\.isWhitespace)
        if let scope { return isBlank ? [] : [find(in: scope)] }
        guard !isBlank else { return store.latest(Self.latest).enumerated().map { result($1, group: "Recent places", number: $0 + 1) } }
        let places = NameSearch.find(words, in: store.sections.flatMap(\.channels), name: { "\($0.name) \($0.personId.flatMap { store.people[$0]?.username } ?? "")" })
        let known = Set(places.compactMap(\.personId))
        let people = NameSearch.find(words, in: store.people.values.filter { !known.contains($0.id) }.sorted { $0.name < $1.name }, name: { "\($0.name) \($0.username)" })
        let here = store.channel.flatMap { store.row(of: $0.id) }.map { [find(in: $0)] } ?? []
        return places.prefix(8).map { result($0, group: "Conversations") } + here + [findEverywhere] + people.prefix(6).map { person in
            Result(id: person.id, group: "People", title: person.name, detail: "@\(person.username)", kind: .person(person)) { close(); store.message(person) }
        } + NameSearch.find(words, in: commands, name: \.id).map { command in
            Result(id: command.id, group: "Commands", title: command.id, detail: "", kind: .command(command.symbol)) { close(); command.run() }
        }
    }
}

/// A key of the keyboard.
private struct Key: View {
    private let name: String
    @Environment(\.theme) private var theme

    init(_ name: String) { self.name = name }

    var body: some View {
        Text(name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.color(.secondary))
            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 18).background(theme.color(.selected), in: .rounded(5))
    }
}

/// The face or the sign of a place.
private struct PlaceSign: View {
    let row: ChannelRow
    let store: ChatStore
    let size: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        if let person = row.personId {
            Face(id: person, name: row.name, picture: store.pictures.face(person), size: size, sign: theme.sign(of: store.presences[person]))
        } else {
            let (top, bottom) = FaceColors.of(row.id)
            Image(systemName: row.kind.symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white).frame(width: size, height: size)
                .background(LinearGradient(colors: [Color(nsColor: top), Color(nsColor: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rounded(size * 0.3))
        }
    }
}
