import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Which page of the settings a link of the sidebar leads to.
public enum SettingsPlace { case general, profile }

/// The team, a box to jump from, the channels by section, and the person.
public struct Sidebar: View {
    private let store: ChatStore
    private let jump: () -> Void
    private let write: () -> Void
    private let browse: () -> Void
    private let create: () -> Void
    private let openSettings: (SettingsPlace) -> Void
    private let signOut: () -> Void
    @State private var closed: Set<String> = []
    @AppStorage("placeFilter") private var filter = PlaceFilter.all
    @State private var leaving: ChannelRow?
    @Environment(\.theme) private var theme

    public init(store: ChatStore, jump: @escaping () -> Void, write: @escaping () -> Void, browse: @escaping () -> Void, create: @escaping () -> Void, openSettings: @escaping (SettingsPlace) -> Void, signOut: @escaping () -> Void) {
        (self.store, self.jump, self.write, self.browse, self.create, self.openSettings, self.signOut) = (store, jump, write, browse, create, openSettings, signOut)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window's own buttons stand here.
            Color.clear.frame(height: 38).windowGrip()
            HStack(spacing: 0) {
                TeamHeader(store: store)
                SignButton("square.and.pencil", label: "New conversation (⌘N)", isFilled: true, action: write).padding(.trailing, 14)
            }
            VStack(spacing: 8) {
                searchBox
                FilterBar(filter: $filter, unread: unread.count)
            }
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
            channels
            PersonFooter(store: store, openSettings: openSettings, signOut: signOut)
        }
        .frame(maxWidth: .infinity)
        .pane(isGlass: true)
        .asksToLeave($leaving, in: store)
    }

    /// Looks like the box it opens.
    private var searchBox: some View {
        Button(action: jump) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .semibold))
                Text("Jump to…").font(TypeScale.body)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(["⌘", "K"], id: \.self) { key in
                        Text(key).font(.system(size: 10.5, weight: .semibold)).frame(width: 17, height: 17).background(theme.color(.hover), in: .rounded(5))
                    }
                }
            }
            .foregroundStyle(theme.color(.tertiary))
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 34)
            .background(theme.color(.raised), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.bare)
        .accessibilityLabel("Jump to a channel, a person or a command")
    }

    private var channels: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                switch filter {
                case .all:
                    BoardLine("Threads", symbol: "bubble.left.and.bubble.right", isOpen: store.board?.page == .threads) { store.open(board: .threads) }
                    BoardLine("Saved", symbol: "bookmark", isOpen: store.board?.page == .saved) { store.open(board: .saved) }
                    ForEach(store.sections, id: \.id) { section in
                        header(section)
                        ForEach(shown(in: section), id: \.id, content: row)
                    }
                case .unread:
                    ForEach(unread, id: \.id, content: row)
                    if store.hasSidebar, unread.isEmpty { nothing("All read", "What is new shows up here.") }
                case .chats:
                    ForEach(chats, id: \.id) { channel in
                        ChatLine(channel: channel, isOpen: store.channel?.id == channel.id, store: store) { store.open(channel: channel.id) }
                            .actionMenu { store.menu(for: channel) { leaving = channel } }
                    }
                    if store.hasSidebar, chats.isEmpty { nothing("No chats yet", "Write to somebody with ⌘N.") }
                }
                if !store.hasSidebar { waiting }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.never)
        .moves(Movement.morph, value: store.presences)
        .moves(Movement.morph, value: filter == .chats ? chats.map(\.id) : [])
    }

    private var unread: [ChannelRow] { store.sections.flatMap(\.channels).filter { $0.isUnread || $0.mentions > 0 } }
    private var chats: [ChannelRow] { store.sections.flatMap(\.channels).filter { $0.kind == .direct || $0.kind == .group }.sorted { $0.lastMs > $1.lastMs } }

    private func nothing(_ title: String, _ about: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
            Text(about).font(TypeScale.detail).foregroundStyle(theme.color(.secondary))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private func row(_ channel: ChannelRow) -> some View {
        ChannelLine(channel: channel, isOpen: store.channel?.id == channel.id, picture: channel.personId.flatMap(store.pictures.face),
                    presence: channel.personId.flatMap { store.presences[$0] },
                    status: channel.personId.flatMap { store.people[$0]?.status }, isTyping: store.typing[channel.id] != nil, pictures: store.pictures) {
            store.open(channel: channel.id)
        }
        .actionMenu { store.menu(for: channel) { leaving = channel } }
    }

    private func header(_ section: ChannelSection) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            name(of: section)
            if !section.isFavorites, !section.isDirect, !section.isOwn {
                MenuButton { [[MenuEntry("Browse channels", "number", run: browse), MenuEntry("New channel", "plus.bubble", run: create)]] } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.color(.tertiary)).frame(width: 24, height: 22).contentShape(.rect)
                }
                .help("Add a channel").accessibilityLabel("Add a channel")
            }
        }
    }

    private func name(of section: ChannelSection) -> some View {
        Button { closed.formSymmetricDifference([section.id]) } label: {
            HStack(spacing: 5) {
                Text(section.name)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(isClosed(section) ? -90 : 0))
                Spacer()
            }
            .font(TypeScale.label)
            .foregroundStyle(theme.color(.tertiary))
            .padding(.horizontal, 9)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .moves(Movement.quick, value: isClosed(section))
        .accessibilityValue(isClosed(section) ? "Closed" : "Open")
    }

    /// What the server says, turned around by a click here.
    private func isClosed(_ section: ChannelSection) -> Bool { section.isCollapsed != closed.contains(section.id) }

    /// A closed section still shows what is unread or open.
    private func shown(in section: ChannelSection) -> [ChannelRow] {
        let channels = section.isDirect ? section.channels.byPresence(store.presences) : section.channels
        return isClosed(section) ? channels.filter { $0.isUnread || $0.mentions > 0 || $0.id == store.channel?.id } : channels
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array([120.0, 90, 140, 70, 110, 95].enumerated()), id: \.offset) { Capsule().frame(width: $1, height: 9) }
        }
        .foregroundStyle(theme.color(.raised))
        .padding(12)
        .accessibilityElement()
        .accessibilityLabel("Loading channels")
    }
}
