import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// What the window shows while no conversation is open: who waits for the person, and where to go.
public struct HomePane: View {
    private let store: ChatStore
    private let jump: () -> Void
    private let write: () -> Void
    private let openSettings: () -> Void
    @Environment(\.theme) private var theme

    public init(store: ChatStore, jump: @escaping () -> Void, write: @escaping () -> Void, openSettings: @escaping () -> Void) {
        (self.store, self.jump, self.write, self.openSettings) = (store, jump, write, openSettings)
    }

    /// Those that wait for the person come first, then the newest.
    static func waiting(_ sections: [ChannelSection], most: Int = 5) -> [ChannelRow] {
        Array(sections.flatMap(\.channels).filter { ($0.isUnread || $0.mentions > 0) && !$0.isMuted }
            .sorted { ($0.mentions > 0 ? 1 : 0, $0.lastMs) > ($1.mentions > 0 ? 1 : 0, $1.lastMs) }.prefix(most))
    }

    static func greeting(at hour: Int) -> String {
        switch hour {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    /// Colleagues who are here now, by the chats one has with them.
    static func here(_ sections: [ChannelSection], _ presences: [String: Presence], most: Int = 7) -> [ChannelRow] {
        Array(sections.flatMap(\.channels).filter { $0.kind == .direct && $0.personId.flatMap { presences[$0] } == .online }.sorted { $0.lastMs > $1.lastMs }.prefix(most))
    }

    public var body: some View {
        let waiting = Self.waiting(store.sections, most: 4), here = Self.here(store.sections, store.presences)
        let recent = store.latest(8).filter { row in !waiting.contains { $0.id == row.id } }.prefix(4)
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                hero(waiting.count)
                if !waiting.isEmpty { part("Waiting for you") { rows(waiting) } }
                if !here.isEmpty { part("Here now") { HStack(alignment: .top, spacing: 4) { ForEach(here, id: \.id, content: person) } } }
                if !recent.isEmpty {
                    part("Pick up where you left off") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) { ForEach(recent, id: \.id, content: card) }
                    }
                }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 32).padding(.vertical, 40)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .pane()
    }

    private func hero(_ waiting: Int) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 18) {
                Face(id: store.me.id, name: store.me.name, picture: store.pictures.face(store.me.id), size: 64, sign: theme.sign(of: store.presences[store.me.id]))
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(TypeScale.label).foregroundStyle(theme.color(.mark))
                    Text("\(Self.greeting(at: Calendar.current.component(.hour, from: .now))), \(store.me.name)")
                        .font(.system(size: 28, weight: .bold)).tracking(-0.4).foregroundStyle(theme.color(.text)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    Text(waiting == 0 ? "You are all caught up" : waiting == 1 ? "One conversation waits for you" : "\(waiting) conversations wait for you").font(.system(size: 14)).foregroundStyle(theme.color(.secondary))
                }
            }
            HStack(spacing: 10) {
                Button(action: jump) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.color(.mark))
                        Text("Search people, channels, messages…").font(.system(size: 14)).foregroundStyle(theme.color(.secondary)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("⌘K").font(TypeScale.label).foregroundStyle(theme.color(.tertiary))
                    }
                    .padding(.horizontal, 18).frame(height: Size.largeButton).glassEffect(.regular.interactive(), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.bare)
                Button(action: write) { Label("New message", systemImage: "square.and.pencil").lineLimit(1).fixedSize() }.buttonStyle(MainButtonStyle(isLarge: true)).fixedSize().help("New message (⌘N)")
                Button(action: openSettings) {
                    Image(systemName: "gearshape").font(.system(size: 15, weight: .medium)).foregroundStyle(theme.color(.text)).frame(width: Size.largeButton, height: Size.largeButton).glassEffect(.regular.interactive(), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.bare).help("Settings (⌘,)").accessibilityLabel("Settings")
            }
        }
    }

    private func part(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.secondary)).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ channels: [ChannelRow]) -> some View {
        VStack(spacing: 2) { ForEach(channels, id: \.id, content: line) }
            .padding(6).background(theme.color(.raised), in: .rounded(18)).overlay { RoundedRectangle.rounded(18).strokeBorder(theme.color(.line), lineWidth: 1) }
    }

    private func person(_ channel: ChannelRow) -> some View {
        Button { store.open(channel: channel.id) } label: {
            VStack(spacing: 7) {
                Face(id: channel.personId ?? "", name: channel.name, picture: store.pictures.face(channel.personId ?? ""), size: 46, sign: theme.sign(of: .online))
                Text(channel.name).font(TypeScale.detail).foregroundStyle(theme.color(.text)).lineLimit(1).truncationMode(.tail)
            }
            .frame(width: 66).modifier(LitPlate(corner: 14, height: 84))
        }
        .buttonStyle(.bare)
    }

    private func card(_ channel: ChannelRow) -> some View {
        Button { store.open(channel: channel.id) } label: {
            HStack(spacing: 12) {
                sign(channel, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(channel.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                        Spacer(minLength: 4)
                        Text(ChatLine.time(channel.lastMs)).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary)).fixedSize()
                    }
                    let about = channel.preview.isEmpty ? channel.purpose : channel.preview
                    if !about.isEmpty { Text(about).font(TypeScale.detail).foregroundStyle(theme.color(.secondary)) }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 4)
            .modifier(LitPlate(corner: 16, height: 62))
            .background(theme.color(.raised), in: .rounded(16))
            .overlay { RoundedRectangle.rounded(16).strokeBorder(theme.color(.line), lineWidth: 1) }
        }
        .buttonStyle(.bare)
    }

    @ViewBuilder private func sign(_ channel: ChannelRow, size: CGFloat) -> some View {
        if let person = channel.personId {
            Face(id: person, name: channel.name, picture: store.pictures.face(person), size: size, sign: theme.sign(of: store.presences[person]))
        } else {
            Image(systemName: channel.kind.symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(theme.color(.mark))
                .frame(width: size, height: size).background(theme.color(.wash), in: .rounded(size * 0.3))
        }
    }

    private func line(_ channel: ChannelRow) -> some View {
        Button { store.open(channel: channel.id) } label: {
            HStack(spacing: 11) {
                sign(channel, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(channel.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                    if !channel.preview.isEmpty { Text(channel.preview).font(TypeScale.detail).foregroundStyle(theme.color(.secondary)) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if channel.mentions > 0 { CountBadge(channel.mentions) } else { Circle().fill(theme.color(.mark)).frame(width: 8, height: 8) }
            }
            .modifier(LitPlate(corner: 14, height: 46))
        }
        .buttonStyle(.bare)
    }
}

/// Lights up below the pointer.
private struct LitPlate: ViewModifier {
    let corner: CGFloat
    let height: CGFloat
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(theme.color(.hover).opacity(isHovered ? 1 : 0), in: .rounded(corner))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .animation(Movement.quick, value: isHovered)
    }
}
