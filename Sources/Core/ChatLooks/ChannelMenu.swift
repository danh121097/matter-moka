import AppKit
import ChatCore
import DesignSystem
import SwiftUI

public extension ChatStore {
    /// What one can do with a channel or a conversation. `isBesideButtons` leaves out what stands
    /// next to the menu as buttons already.
    func menu(for channel: ChannelRow, isBesideButtons: Bool = false, leave: @escaping () -> Void) -> [[MenuEntry]] {
        let isTalk = channel.kind == .direct || channel.kind == .group
        let section = sections.first { $0.channels.contains { $0.id == channel.id } }
        // Favorites has a command of its own, and Mattermost keeps talks and channels apart.
        let others = sections.filter { $0.id != section?.id && !$0.isFavorites && ($0.isOwn || $0.isDirect == isTalk) }
        let isFavorite = section?.isFavorites == true, isNew = channel.isUnread || channel.mentions > 0
        let username = channel.personId.flatMap { people[$0]?.username }
        return [
            [isNew ? MenuEntry("Mark as read", "checkmark.circle") { self.markRead(channel.id) } : MenuEntry("Mark as unread", "envelope.badge") { self.markUnread(channel.id) }],
            (isBesideButtons ? [] : [MenuEntry(isFavorite ? "Remove from Favorites" : "Add to Favorites", isFavorite ? "star.slash" : "star") { self.setFavorite(channel.id, !isFavorite) },
             MenuEntry(channel.isMuted ? "Unmute" : "Mute", channel.isMuted ? "bell" : "bell.slash") { self.setMuted(channel.id, !channel.isMuted) }])
                + (others.isEmpty ? [] : [MenuEntry("Move to", "folder", children: others.map { other in MenuEntry(other.name, "folder") { self.move(channel: channel.id, to: other.id) } })]),
            isTalk ? [] : [MenuEntry("People…", "person.2") { self.showMembers(of: channel.id) }],
            [MenuEntry("Copy", "doc.on.doc", children: [MenuEntry("Name", "textformat") { copy(channel.name) }]
                + (username.map { name in [MenuEntry("Username", "at") { copy("@\(name)") }] } ?? [])
                + [MenuEntry("Link", "link") { copy(self.address(of: channel)) }])],
            isTalk ? [MenuEntry("Close conversation", "xmark") { self.remove(channel) }]
                : channel.shortName == "town-square" ? [] : [MenuEntry("Leave channel…", "rectangle.portrait.and.arrow.right", isRed: true, run: leave)]
        ]
    }
}

public extension View {
    /// Asks before the person leaves the channel that is put into `leaving`.
    func asksToLeave(_ leaving: Binding<ChannelRow?>, in store: ChatStore) -> some View {
        asks(leaving) { channel in
            Question("Leave \(channel.name)?", channel.kind == .private ? "It is private: somebody in it has to invite you back." : "You can join it again at any time.",
                     symbol: "rectangle.portrait.and.arrow.right", action: "Leave") { store.remove(channel) }
        }
    }
}

@MainActor private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
