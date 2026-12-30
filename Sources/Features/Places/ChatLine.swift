import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Which places the sidebar shows.
public enum PlaceFilter: String, CaseIterable, Identifiable {
    case all, unread, chats

    public var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct FilterBar: View {
    @Binding var filter: PlaceFilter
    let unread: Int

    var body: some View {
        Segments(PlaceFilter.allCases.map { .init($0, $0.title, count: $0 == .unread ? unread : 0) }, selection: $filter, height: 26, isFilling: true)
    }
}

/// A conversation with its last words, as in a list of chats.
struct ChatLine: View {
    let channel: ChannelRow
    let isOpen: Bool
    let store: ChatStore
    let open: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    private var isLoud: Bool { channel.isUnread || channel.mentions > 0 }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                if let person = channel.personId {
                    Face(id: person, name: channel.name, picture: store.pictures.face(person), size: 36, sign: theme.sign(of: store.presences[person]))
                } else {
                    Image(systemName: channel.kind.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.color(isOpen ? .text : .secondary))
                        .frame(width: 36, height: 36).background(theme.color(.raised), in: Circle())
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(channel.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                        Spacer(minLength: 0)
                        Text(Self.time(channel.lastMs)).font(TypeScale.detail).foregroundStyle(theme.color(isLoud ? .mark : .tertiary))
                    }
                    HStack(spacing: 6) {
                        if let names = store.typing[channel.id] {
                            TypingDots(size: 4, .mark)
                            Text(channel.kind == .direct ? "typing" : "\(names[0]) is typing").font(TypeScale.detail).foregroundStyle(theme.color(.mark))
                        } else {
                        Text(channel.preview.isEmpty ? " " : channel.preview).font(TypeScale.detail).foregroundStyle(theme.color(isOpen || isLoud ? .text : .secondary)).opacity(isOpen ? 0.85 : 1)
                        }
                        Spacer(minLength: 0)
                        if channel.isMuted { Image(systemName: "bell.slash.fill").font(.system(size: 10)).foregroundStyle(theme.color(.tertiary)).help("Notifications are off") }
                        if channel.mentions > 0 { CountBadge(channel.mentions) }
                    }
                    .frame(height: 16)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 54)
            .background { if isOpen { RoundedRectangle.rounded(14).fill(theme.color(.mine)) } else if isHovered { RoundedRectangle.rounded(14).fill(theme.color(.hover)) } }
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// The clock for today, the day for this week, and the date before that.
    static func time(_ milliseconds: Int64, now: Date = .now, calendar: Calendar = .current) -> String {
        guard milliseconds > 0 else { return "" }
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: now) ?? now) { return "Yesterday" }
        if now.timeIntervalSince(date) < 6 * 24 * 3600 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.day().month(.defaultDigits))
    }
}
