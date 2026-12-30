import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

extension Person: Identifiable {}

/// Who somebody is, and what one can do about it.
struct PersonCard: View {
    let store: ChatStore
    let person: Person
    @State private var copied: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    private var presence: Presence? { store.presences[person.id] }

    var body: some View {
        VStack(spacing: 0) {
            theme.fill.frame(height: 84)
                .overlay(alignment: .topTrailing) {
                    // White on a dark plate can be seen on every theme, bright ones too.
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: Size.signButton, height: Size.signButton).background(.black.opacity(0.5), in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(.bare).help("Close").accessibilityLabel("Close").keyboardShortcut(.cancelAction).padding(12)
                }
            Face(id: person.id, name: person.name, picture: store.pictures.face(person.id), size: 88, sign: theme.sign(of: presence))
                .padding(4).background(theme.color(.solid), in: Circle())
                .padding(.top, -48)
            VStack(spacing: 4) {
                HStack(spacing: 7) {
                    Text(person.name).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                    if let rank { Text(rank).font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.color(.mark)).padding(.horizontal, 7).frame(height: 18).background(theme.color(.wash), in: Capsule()) }
                }
                Text(["@\(person.username)", presence?.words(lastSeen: store.lastSeen[person.id]) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(TypeScale.body).foregroundStyle(theme.color(.secondary))
                if let status = person.status {
                    HStack(spacing: 6) {
                        StatusSign(status, pictures: store.pictures)
                        Text(status.text).font(TypeScale.body).foregroundStyle(theme.color(.text))
                    }
                    .padding(.horizontal, 11).padding(.vertical, 5).background(theme.color(.raised), in: Capsule()).padding(.top, 6)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.top, 10).padding(.horizontal, 18)
            facts
            HStack(spacing: 10) {
                Button("Copy username") { copy("@\(person.username)"); dismiss() }.buttonStyle(QuietButtonStyle(isWide: true))
                Button(person.id == store.me.id ? "Notes to myself" : "Message") { dismiss(); store.message(person) }
                    .buttonStyle(MainButtonStyle(isWide: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 20)
        }
        .frame(width: 350)
        .background(theme.color(.solid))
    }

    private var rank: String? { person.isBot ? "BOT" : person.rank == .admin ? "ADMIN" : person.rank == .guest ? "GUEST" : nil }

    /// Only what they told the server. A click copies it.
    @ViewBuilder private var facts: some View {
        let known = [("Full name", "person.text.rectangle", person.fullName == person.name ? "" : person.fullName), ("Nickname", "quote.bubble", person.nickname == person.name ? "" : person.nickname),
                     ("Title", "briefcase", person.position), ("Email", "envelope", person.email)].filter { !$0.2.isEmpty }
        let zone = person.timeZone.isEmpty ? nil : TimeZone(identifier: person.timeZone)
        if !known.isEmpty || zone != nil {
            VStack(spacing: 0) {
                ForEach(Array(known.enumerated()), id: \.offset) { index, fact in
                    if index > 0 { theme.color(.line).frame(height: 1).padding(.leading, 42) }
                    Button { copy(fact.2) } label: { line(fact.0, fact.1, fact.2, sign: copied == fact.2 ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(.bare).help("Copy").accessibilityHint("Copies it")
                }
                if let zone {
                    if !known.isEmpty { theme.color(.line).frame(height: 1).padding(.leading, 42) }
                    // Moves on with the clock, and only while the card is open.
                    TimelineView(.everyMinute) { line("Local time", "clock", Self.time(at: $0.date, in: zone), sign: nil) }
                }
            }
            .background(theme.color(.raised), in: .rounded(16))
            .overlay { RoundedRectangle.rounded(16).strokeBorder(theme.color(.line), lineWidth: 1) }
            .padding(.horizontal, 18).padding(.top, 16)
        }
    }

    private func line(_ title: String, _ symbol: String, _ value: String, sign: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.color(.mark)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
                Text(value).font(TypeScale.body).foregroundStyle(theme.color(.text)).truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let sign { Image(systemName: sign).font(.system(size: 11)).foregroundStyle(theme.color(.tertiary)).contentTransition(.symbolEffect(.replace)) }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .contentShape(.rect)
    }

    private func copy(_ words: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
        copied = words
    }

    /// "15:10, 2 h behind you", since that is what one wants to know before writing.
    static func time(at date: Date, in zone: TimeZone, here: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        let minutes = (zone.secondsFromGMT(for: date) - here.secondsFromGMT(for: date)) / 60
        guard minutes != 0 else { return "\(date.formatted(style)), as yours" }
        let (hours, rest) = (abs(minutes) / 60, abs(minutes) % 60)
        let gap = [hours > 0 ? "\(hours) h" : "", rest > 0 ? "\(rest) min" : ""].filter { !$0.isEmpty }.joined(separator: " ")
        return "\(date.formatted(style)), \(gap) \(minutes > 0 ? "ahead of" : "behind") you"
    }
}
