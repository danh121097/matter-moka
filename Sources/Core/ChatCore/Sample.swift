import ChatBridge
import Foundation

public extension ChatStore {
    /// Made-up people, channels and `count` messages, without a server.
    static func sample(messages count: Int = 10_000) -> ChatStore {
        func channel(_ id: String, _ kind: ChannelKind = .public, unread: Bool = false, mentions: UInt32 = 0, person: String? = nil,
                     name: String? = nil, purpose: String = "", preview: String = "") -> ChannelRow {
            ChannelRow(id: id, kind: kind, name: name ?? id, shortName: id, purpose: purpose, personId: person, isUnread: unread, mentions: mentions,
                       isMuted: false, lastMs: Int64(Date.now.timeIntervalSince1970 * 1000), preview: preview)
        }
        func section(_ name: String, favorites: Bool = false, direct: Bool = false, _ channels: [ChannelRow]) -> ChannelSection {
            ChannelSection(id: name, name: name, isFavorites: favorites, isDirect: direct, isOwn: false, isCollapsed: false, channels: channels)
        }
        let people = [("alex", "Alex Morgan"), ("lena", "Lena Hart"), ("marco", "Marco Rossi"), ("nina", "Nina Patel"), ("ben", "Ben Walker"), ("hugo", "Hugo Martin")]
            .map { Person(id: $0.0, username: $0.0, name: $0.1, position: "", picture: 0, isBot: false, status: $0.0 == "nina" ? StatusRow(emoji: "headphones", glyph: "🎧", picture: nil, text: "Focus until 11:00", until: nil) : nil, fullName: $0.1, nickname: "", email: "\($0.0)@example.com", timeZone: $0.0 == "lena" ? "Europe/Paris" : "Europe/London", rank: $0.0 == "lena" ? .admin : .member) }
        let store = ChatStore(sample: [
            .teams(teams: [Team(id: "north", shortName: "north", name: "North Studio", isUnread: true, mentions: 3)], chosen: "north"),
            .sidebar(sections: [
                section("Favorites", favorites: true, [channel("product-launch", purpose: "Launch on January 15 · everything about 1.0"), channel("leadership", .private)]),
                section("Channels", [channel("ios-app", .private, unread: true, mentions: 2), channel("general", unread: true),
                                     channel("design-review", unread: true), channel("backend-rust", .private), channel("random")]),
                section("Direct Messages", direct: true, [
                    channel("dm-lena", .direct, unread: true, mentions: 1, person: "lena", name: "Lena Hart", preview: "Yes, sending the dark one now"),
                    channel("dm-marco", .direct, person: "marco", name: "Marco Rossi"), channel("dm-nina", .direct, person: "nina", name: "Nina Patel"),
                    channel("dm-hugo", .direct, person: "hugo", name: "Hugo Martin")
                ])
            ]),
            .people(people: people),
            .presences(of: ["alex": .online, "lena": .online, "marco": .away, "nina": .busy, "hugo": .online], lastSeen: ["marco": Int64(Date.now.timeIntervalSince1970 * 1000) - 25 * 60_000]),
            .connection(link: .online)
        ])
        store.open(channel: "product-launch")
        store.fill(messages: count)
        return store
    }

    /// Fills the open thread with a message and its replies.
    func fillThread() {
        let all = sampleRows(count: 60).filter { $0.kind == .message }
        guard let thread, var root = all.first(where: { $0.files.isEmpty && $0.replies == nil }) else { return }
        (root.isRoot, root.startsGroup) = (true, true)
        var line = root
        (line.key, line.kind, line.isRoot) = ("replies", .replies, false)
        line.replies = Replies(count: 4, lastMs: 0, people: [], names: [], isFollowing: true)
        let rows = [root, line] + all.suffix(4)
        let changes = ListChanges(removed: [], inserted: rows.enumerated().map { PlacedRow(index: UInt32($0.offset), row: $0.element) }, updated: [], count: UInt32(rows.count), startsOver: true)
        take([.event(.messages(place: thread.id, changes: changes))])
    }

    /// Fills the open channel with made-up messages.
    func fill(messages count: Int) {
        let rows = sampleRows(count: UInt32(count))
        let changes = ListChanges(removed: [], inserted: rows.enumerated().map { PlacedRow(index: UInt32($0.offset), row: $0.element) },
                                  updated: [], count: UInt32(rows.count), startsOver: true)
        guard let channel else { return }
        take([.event(.messages(place: channel.id, changes: changes)), .event(.history(place: channel.id, atStart: true, atEnd: true, failed: false))])
    }
}
