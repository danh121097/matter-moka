import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Who is in a channel, and who could be added to it.
public struct MembersPanel: View {
    private let store: ChatStore
    private let members: MembersStore
    private let close: () -> Void
    @State private var words = ""
    @State private var isAdding = false
    @State private var marked = 0
    @State private var removing: Person?
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, members: MembersStore, close: @escaping () -> Void) { (self.store, self.members, self.close) = (store, members, close) }

    private var channel: String { store.row(of: members.channelID)?.name ?? "" }
    private var all: [Person]? { isAdding ? members.outsiders : members.people }

    public var body: some View {
        let found = Array(NameSearch.find(words, in: all ?? [], name: { "\($0.name) \($0.username)" }).prefix(300))
        FloatingBox(close: close) {
            PanelSearch(symbol: isAdding ? "person.badge.plus" : "person.2", prompt: isAdding ? "Add somebody to \(channel)" : "People in \(channel)", words: $words, isWaiting: all == nil && members.problem == nil, isTyping: $isTyping,
                        submit: { if found.indices.contains(marked) { choose(found[marked]) } }) {
                if !found.isEmpty { marked = (marked + $0 + found.count) % found.count }
            }
            HStack {
                Segments([.init(false, members.people.map { "In the channel (\($0.count))" } ?? "In the channel"), .init(true, "Add people")], selection: $isAdding, height: 25)
                Spacer()
            }
            .padding(.horizontal, 17).padding(.bottom, 12)
            theme.color(.line).frame(height: 1)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { index, person in
                            line(person, isMarked: index == marked).onHover { if $0 { marked = index } }
                        }
                        if let problem = members.problem {
                            VStack(spacing: 0) {
                                PanelNote(problem)
                                Button("Try again", action: members.load).buttonStyle(QuietButtonStyle())
                            }
                        } else if all != nil, found.isEmpty {
                            PanelNote(isAdding && words.isEmpty ? "Everybody is here already" : "Nobody by that name")
                        }
                    }
                    .padding(8)
                }
                .frame(height: 340)
                .scrollIndicators(.never)
                .onChange(of: marked) { if found.indices.contains(marked) { scroll.scrollTo(found[marked].id) } }
            }
        }
        .takesCursor($isTyping)
        .onChange(of: words) { marked = 0 }
        .onChange(of: isAdding) { (words, marked, isTyping) = ("", 0, true) }
        .asks($removing) { person in
            Question("Remove \(person.name)?", "They leave \(channel) and stop getting its messages. You can add them again.", symbol: "person.badge.minus", action: "Remove") { members.remove(person) }
        }
    }

    /// Adds somebody, or writes to one who is in already.
    private func choose(_ person: Person) {
        if isAdding { return members.add(person) }
        guard person.id != store.me.id else { return }
        close()
        store.message(person)
    }

    private func line(_ person: Person, isMarked: Bool) -> some View {
        HStack(spacing: 12) {
            Button { choose(person) } label: {
                HStack(spacing: 12) {
                    Face(id: person.id, name: person.name, picture: store.pictures.face(person.id), size: 28, sign: theme.sign(of: store.presences[person.id]))
                    Text(person.name).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.color(.text))
                    Text(person.id == store.me.id ? "you" : "@\(person.username)").font(TypeScale.body).foregroundStyle(theme.color(.tertiary))
                    if !isAdding, members.admins.contains(person.id) {
                        Text("Admin").font(TypeScale.label).foregroundStyle(theme.color(.mark)).padding(.horizontal, 8).frame(height: 18).background(theme.color(.wash), in: Capsule())
                    }
                    Spacer(minLength: 0)
                    if isAdding { Text("Add").font(TypeScale.bodyStrong).foregroundStyle(theme.color(.mark)) }
                }
                .frame(height: 42)
                .contentShape(.rect)
            }
            .buttonStyle(.bare)
            if !isAdding, person.id != store.me.id { SignButton("person.badge.minus", label: "Remove \(person.name)") { removing = person }.opacity(isMarked ? 1 : 0) }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .background(theme.color(.selected).opacity(isMarked ? 1 : 0), in: .rounded(12))
        .transition(.opacity)
    }
}

/// The line one types in at the top of a panel.
struct PanelSearch: View {
    let symbol: String
    let prompt: String
    @Binding var words: String
    let isWaiting: Bool
    let isTyping: FocusState<Bool>.Binding
    let submit: () -> Void
    let move: (Int) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(theme.color(.mark)).frame(width: 28).accessibilityHidden(true)
            TextField("", text: $words, prompt: Text(prompt)).textFieldStyle(.plain).font(.system(size: 20)).foregroundStyle(theme.color(.text)).focused(isTyping).accessibilityLabel(prompt)
                .onSubmit(submit)
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
            if isWaiting { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 20).frame(height: 66)
    }
}

struct PanelNote: View {
    private let words: String
    @Environment(\.theme) private var theme

    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(TypeScale.body).foregroundStyle(theme.color(.secondary)).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(28) }
}
