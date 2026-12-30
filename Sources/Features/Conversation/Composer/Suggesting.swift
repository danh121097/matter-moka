import ChatCore
import ChatLooks
import DesignSystem
import Foundation

/// What the person is naming at the end of what they wrote: `@li`, `~gen`, `:tad` or `/rem`.
struct NamedStart: Equatable {
    enum Kind: Equatable { case person, channel, emoji, command }

    let kind: Kind
    let words: String
    /// What a choice takes the place of.
    let range: NSRange

    init?(in text: String, caret: Int) {
        let before = (text as NSString).substring(to: min(caret, (text as NSString).length))
        if before.hasPrefix("/"), !before.contains("\n") {
            (kind, words, range) = (.command, before, NSRange(location: 0, length: (before as NSString).length))
            return
        }
        guard let match = before.firstMatch(of: /(?:^|[\s(])([@~:])([\p{L}\p{N}._+-]*)$/) else { return nil }
        let words = String(match.2)
        switch match.1 {
        case "@": kind = .person
        case "~": kind = .channel
        // Two letters, or every time would open a list.
        default:
            guard words.count >= 2 else { return nil }
            kind = .emoji
        }
        self.words = words
        let length = (words as NSString).length + 1
        range = NSRange(location: (before as NSString).length - length, length: length)
    }
}

struct Suggestion: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    /// What is written when it is chosen.
    let text: String
    var person: Person?
    var emoji: EmojiChoice?
    var symbol: String?
}

@MainActor
enum Suggesting {
    static let most = 7

    static func find(_ start: NamedStart, store: ChatStore, conversation: ConversationStore) -> [Suggestion] {
        switch start.kind {
        case .person: people(start.words, store)
        case .channel:
            NameSearch.find(start.words, in: store.sections.flatMap(\.channels).filter { $0.kind == .public || $0.kind == .private }, name: \.name).prefix(most).map {
                Suggestion(id: $0.id, title: $0.name, detail: "", text: "~\($0.shortName) ", symbol: $0.kind.symbol)
            }
        case .emoji:
            EmojiCatalog.shared.find(start.words, server: store.emoji, most: most).map {
                Suggestion(id: $0.name, title: ":\($0.name):", detail: "", text: ($0.id == nil ? EmojiCatalog.shared.toned($0).glyph : ":\($0.name):") + " ", emoji: $0)
            }
        case .command:
            conversation.commands.line == start.words ? conversation.commands.rows.prefix(most).map {
                Suggestion(id: $0.line, title: "\($0.line) \($0.hint)", detail: $0.about, text: $0.line + " ", symbol: "slash.circle")
            } : []
        }
    }

    private static func people(_ words: String, _ store: ChatStore) -> [Suggestion] {
        let people = store.people.values.sorted { $0.name < $1.name }
        let all = [("channel", "Everyone in this channel"), ("here", "Everyone who is online"), ("all", "Everyone in this channel")]
            .filter { !words.isEmpty && $0.0.hasPrefix(words.lowercased()) }
            .map { Suggestion(id: $0.0, title: "@\($0.0)", detail: $0.1, text: "@\($0.0) ", symbol: "megaphone") }
        return Array((NameSearch.find(words, in: people, name: { "\($0.name) \($0.username)" }).map {
            Suggestion(id: $0.id, title: $0.name, detail: "@\($0.username)", text: "@\($0.username) ", person: $0)
        } + all).prefix(most))
    }
}
