import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// The person at the foot of the sidebar. A click opens their menu.
struct PersonFooter: View {
    let store: ChatStore
    let openSettings: (SettingsPlace) -> Void
    let signOut: () -> Void
    @State private var isOpen = false
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 9) {
                Face(id: store.me.id, name: store.me.name, picture: store.pictures.face(store.me.id), size: 30, sign: theme.sign(of: store.presences[store.me.id]))
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.me.name).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                    Text(about).font(TypeScale.detail).foregroundStyle(theme.color(.secondary))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let status = store.me.status { StatusSign(status, pictures: store.pictures) }
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.color(.tertiary))
            }
            .padding(.horizontal, 10)
            .frame(height: 46)
            .background(theme.color(.hover).opacity(isHovered || isOpen ? 1 : 0), in: .rounded(13))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .padding(6)
        .overlay(alignment: .top) { HeaderLine() }
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            PersonMenu(store: store, openSettings: { isOpen = false; openSettings($0) }, signOut: { isOpen = false; signOut() }).environment(\.theme, theme)
        }
        .accessibilityHint("Your status, settings and signing out")
    }

    private var about: String {
        if let words = store.me.status?.text, !words.isEmpty { return words }
        return store.presences[store.me.id]?.words ?? "@\(store.me.username)"
    }
}

struct PersonMenu: View {
    let store: ChatStore
    let openSettings: (SettingsPlace) -> Void
    let signOut: () -> Void
    @State private var isResting = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Face(id: store.me.id, name: store.me.name, picture: store.pictures.face(store.me.id), size: 44, sign: theme.sign(of: presence))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.me.name).font(TypeScale.title).foregroundStyle(theme.color(.text))
                    Text(presence.words).font(TypeScale.body).foregroundStyle(theme.color(.secondary))
                }
            }
            .padding(16)
            StatusEditor(store: store).padding(.horizontal, 12).padding(.bottom, 10)
            MenuDivider()
            ZStack(alignment: .top) {
                if isResting {
                    DisturbPage(store: store) { isResting = false }.transition(.offset(x: 24).combined(with: .opacity))
                } else {
                    lines.transition(.offset(x: -24).combined(with: .opacity))
                }
            }
            .clipped()
            .moves(Movement.glide, value: isResting)
        }
        .padding(.bottom, 8)
        .frame(width: 290)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([Presence.online, .away, .offline], id: \.self) { choice in
                MenuLine(title: choice.words, isChosen: presence == choice) { if let sign = theme.sign(of: choice) { SignDot(sign, size: 10) } } action: { store.setPresence(choice) }
            }
            MenuLine(title: Presence.busy.words, isChosen: presence == .busy, hasMore: true) { if let sign = theme.sign(of: .busy) { SignDot(sign, size: 10) } } action: { isResting = true }
            MenuDivider()
            MenuLine(title: "Profile") { Image(systemName: "person.crop.circle") } action: { openSettings(.profile) }
            MenuLine(title: "Settings", keys: "⌘,") { Image(systemName: "gearshape") } action: { openSettings(.general) }
            MenuDivider()
            MenuLine(title: "Sign out…", isRed: true) { Image(systemName: "rectangle.portrait.and.arrow.right") } action: { signOut() }
        }
    }

    private var presence: Presence { store.presences[store.me.id] ?? .offline }
}

/// "Do not disturb", for as long as it is chosen for. It takes the place of the menu it was in.
private struct DisturbPage: View {
    let store: ChatStore
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuLine(title: Presence.busy.words, isStrong: true) { Image(systemName: "chevron.left") } action: { back() }
            MenuDivider()
            line("Until I turn it off", "infinity", 0)
            line("For 30 minutes", "clock", 30)
            line("For 1 hour", "clock", 60)
            line("For 2 hours", "clock", 120)
            line("For 4 hours", "clock", 240)
            line("Until tomorrow at 8", "sunrise", Self.untilMorning)
        }
    }

    private func line(_ title: String, _ symbol: String, _ minutes: UInt32) -> some View {
        MenuLine(title: title) { Image(systemName: symbol) } action: {
            store.setPresence(.busy, minutes: minutes)
            back()
        }
    }

    private static var untilMorning: UInt32 {
        let morning = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 8), matchingPolicy: .nextTime) ?? .now
        return UInt32(max(1, morning.timeIntervalSinceNow / 60))
    }
}
