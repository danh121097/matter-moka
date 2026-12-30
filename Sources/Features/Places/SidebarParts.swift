import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

struct ChannelLine: View {
    let channel: ChannelRow
    let isOpen: Bool
    let picture: CGImage?
    let presence: Presence?
    let status: StatusRow?
    let isTyping: Bool
    let pictures: Pictures
    let open: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    private var isLoud: Bool { channel.isUnread || channel.mentions > 0 }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                sign.frame(width: 20)
                Text(channel.name).lineLimit(1).truncationMode(.middle)
                if isTyping { TypingDots(size: 4, .mark) } else if let status { StatusSign(status, pictures: pictures, size: 13) }
                Spacer(minLength: 4)
                if channel.isMuted { Image(systemName: "bell.slash.fill").font(.system(size: 10)).foregroundStyle(theme.color(.tertiary)).help("Notifications are off") }
                if channel.mentions > 0 {
                    CountBadge(channel.mentions)
                } else if channel.isUnread, !isOpen {
                    Circle().fill(theme.color(.mark)).frame(width: 7, height: 7)
                }
            }
            .font(isLoud || isOpen ? TypeScale.bodyStrong : TypeScale.body)
            .foregroundStyle(theme.color(isOpen || isLoud ? .text : .secondary))
            .padding(.horizontal, 9)
            .frame(height: Size.sidebarRow)
            .background {
                if isOpen { RoundedRectangle.rounded(Corner.row).fill(theme.color(.mine)) } else if isHovered { RoundedRectangle.rounded(Corner.row).fill(theme.color(.hover)) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .accessibilityLabel(channel.name)
        .accessibilityValue([channel.isUnread ? "Unread" : "", channel.mentions > 0 ? "\(channel.mentions) for you" : "", channel.isMuted ? "Muted" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    @ViewBuilder private var sign: some View {
        if let person = channel.personId {
            Face(id: person, name: channel.name, picture: picture, size: 20, sign: theme.sign(of: presence))
        } else {
            Image(systemName: channel.kind.symbol).font(.system(size: 12, weight: .semibold))
        }
    }
}

/// A page of what comes from many channels, above the channels.
struct BoardLine: View {
    private let title: String, symbol: String
    private let isOpen: Bool
    private let open: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    init(_ title: String, symbol: String, isOpen: Bool, open: @escaping () -> Void) { (self.title, self.symbol, self.isOpen, self.open) = (title, symbol, isOpen, open) }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 20)
                Text(title).font(isOpen ? TypeScale.bodyStrong : TypeScale.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(theme.color(isOpen ? .text : .secondary))
            .padding(.horizontal, 9).frame(height: Size.sidebarRow)
            .background(theme.color(isOpen ? .mine : .hover).opacity(isOpen || isHovered ? 1 : 0), in: .rounded(Corner.row))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

struct TeamHeader: View {
    let store: ChatStore
    @Environment(\.theme) private var theme

    private var name: String { store.teams.first { $0.id == store.team }?.name ?? store.account.host }

    var body: some View {
        // With one team there is nothing to choose, and a disabled menu would look switched off.
        if store.teams.count > 1 { menu } else { label }
    }

    private var menu: some View {
        MenuButton { [store.teams.map { team in
            MenuEntry(team.mentions > 0 ? "\(team.name) (\(team.mentions))" : team.name, "person.2", isChosen: team.id == store.team) { store.choose(team: team.id) }
        }] } label: { label }
    }

    private var label: some View {
        HStack(spacing: 10) {
            Text(FaceColors.initials(of: name)).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.color(.onFill))
                .frame(width: 32, height: 32).background(theme.fill, in: .rounded(9)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(TypeScale.title).foregroundStyle(theme.color(.text))
                Text(status).font(TypeScale.detail).foregroundStyle(theme.color(store.link == .offline ? .amber : .secondary)).contentTransition(.opacity)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if store.teams.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.color(.tertiary)) }
        }
        .padding(.horizontal, 14)
        .contentShape(.rect)
        .animation(Movement.quick, value: store.link)
        .accessibilityLabel("Team \(name), \(status)")
    }

    private var status: String {
        switch store.link {
        case .online: store.account.host
        case .connecting: "Connecting…"
        case .loading: "Catching up…"
        case .offline: "Offline. Messages wait here."
        }
    }
}
