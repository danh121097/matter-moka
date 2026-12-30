import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Who a new conversation is with: one person, or up to seven for a group.
public struct PeoplePanel: View {
    private let store: ChatStore
    private let close: () -> Void
    @State private var words = ""
    @State private var chosen: [Person] = []
    @State private var marked = 0
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, close: @escaping () -> Void) { (self.store, self.close) = (store, close) }

    private var isFull: Bool { chosen.count >= ChatStore.mostPeople }

    /// Those one knows already are there at once, the rest when the server has answered.
    private var found: [Person] {
        let all = store.directory ?? store.everybodyKnown
        let picked = Set(chosen.map(\.id))
        let open = all.filter { !picked.contains($0.id) }
        guard !words.allSatisfy(\.isWhitespace) else {
            return Array(open.sorted { (store.presences[$0.id] ?? .offline).rank < (store.presences[$1.id] ?? .offline).rank }.prefix(50))
        }
        return Array(NameSearch.find(words, in: open, name: { "\($0.name) \($0.username)" }).prefix(50))
    }

    public var body: some View {
        let found = found
        FloatingBox(close: close) {
            box(found)
            theme.color(.line).frame(height: 1)
            list(found)
            if !chosen.isEmpty { foot.transition(.offset(y: 10).combined(with: .opacity)) }
        }
        .moves(Movement.morph, value: chosen)
        .takesCursor($isTyping)
        .onAppear {
            store.loadDirectory()
        }
        .onDisappear(perform: store.forgetDirectory)
        .onChange(of: words) { marked = 0 }
    }

    private func box(_ found: [Person]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.color(.mark)).frame(width: 28)
                TextField("", text: $words, prompt: Text(chosen.isEmpty ? "Who do you want to write to?" : isFull ? "No more than \(ChatStore.mostPeople) people" : "Add somebody else…"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .foregroundStyle(theme.color(.text))
                    .focused($isTyping)
                    .accessibilityLabel("Name")
                    .onSubmit { submit(found) }
                    .onKeyPress(.downArrow) { move(1, found.count) }
                    .onKeyPress(.upArrow) { move(-1, found.count) }
                    .onKeyPress(.delete) {
                        guard words.isEmpty, !chosen.isEmpty else { return .ignored }
                        chosen.removeLast()
                        return .handled
                    }
                if store.directory == nil { ProgressView().controlSize(.small) }
            }
            .frame(height: 42)
            if !chosen.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(chosen, id: \.id) { person in
                            Button { chosen.removeAll { $0.id == person.id } } label: {
                                HStack(spacing: 6) {
                                    Face(id: person.id, name: person.name, picture: store.pictures.face(person.id), size: 20)
                                    Text(person.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(theme.color(.tertiary))
                                }
                                .padding(.leading, 5).padding(.trailing, 9).frame(height: 28)
                                .background(theme.color(.selected), in: Capsule())
                            }
                            .buttonStyle(.bare)
                            .accessibilityLabel("Remove \(person.name)")
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// Return takes the marked one, and with nothing typed it begins the conversation.
    private func submit(_ found: [Person]) {
        if words.isEmpty, !chosen.isEmpty { begin() } else if found.indices.contains(marked) { add(found[marked]) }
    }

    private func add(_ person: Person) {
        guard !isFull else { return }
        chosen.append(person)
        words = ""
        marked = 0
        isTyping = true
    }

    private func begin() {
        let people = chosen
        close()
        store.message(people)
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        if count > 0 { marked = (marked + step + count) % count }
        return .handled
    }

    private func list(_ found: [Person]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { index, person in
                        Button { add(person) } label: { line(person, isMarked: index == marked) }
                            .buttonStyle(.bare)
                            .id(person.id)
                            .onHover { if $0 { marked = index } }
                    }
                    if found.isEmpty { Text("Nobody by that name").font(TypeScale.body).foregroundStyle(theme.color(.secondary)).padding(28) }
                }
                .padding(8)
            }
            .frame(height: 330)
            .scrollIndicators(.never)
            .onChange(of: marked) { if found.indices.contains(marked) { scroll.scrollTo(found[marked].id) } }
        }
        .disabled(isFull)
    }

    private func line(_ person: Person, isMarked: Bool) -> some View {
        HStack(spacing: 12) {
            Face(id: person.id, name: person.name, picture: store.pictures.face(person.id), size: 28, sign: theme.sign(of: store.presences[person.id]))
            Text(person.name).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.color(.text))
            Text("@\(person.username)").font(TypeScale.body).foregroundStyle(theme.color(.tertiary))
            Spacer(minLength: 0)
            Text(person.position).font(TypeScale.body).foregroundStyle(theme.color(.tertiary))
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(theme.color(.selected).opacity(isMarked ? 1 : 0), in: .rounded(12))
        .contentShape(.rect)
    }

    private var foot: some View {
        HStack {
            Text(chosen.count == 1 ? "Add more people for a group" : "A group of \(chosen.count + 1) with you").font(TypeScale.body).foregroundStyle(theme.color(.secondary))
            Spacer()
            Button(chosen.count == 1 ? "Write to \(chosen[0].name)" : "Start the group", action: begin).buttonStyle(MainButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { theme.color(.line).frame(height: 1) }
    }
}
