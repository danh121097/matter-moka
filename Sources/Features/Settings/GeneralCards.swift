import AppKit
import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI
import SystemAccess

/// How the app looks and tells, and the account it is for.
struct GeneralCards: View {
    let store: ChatStore
    let signOut: () -> Void

    var body: some View {
        MessagesCard()
        ThemeCard()
        NotificationsCard(store: store)
        MacCard()
        AccountCard(store: store, signOut: signOut)
    }
}

private struct MessagesCard: View {
    @AppStorage(Preferences.messageLook) private var look = MessageLook.rows
    @AppStorage(Preferences.wallpaper) private var wallpaper = Wallpaper.doodles
    @AppStorage(Preferences.wallpaperPicture) private var pictures = 0
    @State private var isChoosing = false
    @State private var hasFailed = false
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "How messages look") {
            HStack(spacing: 10) {
                ForEach(MessageLook.allCases) { choice in
                    Button { look = choice } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            sketch(choice).frame(maxWidth: .infinity).frame(height: 66).background(theme.color(.code), in: .rounded(11))
                            Text(choice.title).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                            Text(choice.about).font(TypeScale.detail).foregroundStyle(theme.color(.secondary)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.color(look == choice ? .wash : .hover), in: .rounded(16))
                        .overlay { RoundedRectangle.rounded(16).strokeBorder(theme.color(.mark), lineWidth: 2).opacity(look == choice ? 1 : 0) }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.bare)
                    .accessibilityAddTraits(look == choice ? .isSelected : [])
                }
            }
            if look == .bubbles { backgrounds.transition(.offset(y: -8).combined(with: .opacity)) }
        }
        .moves(Movement.morph, value: look)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image]) { result in
            guard case .success(let file) = result else { return }
            Task {
                hasFailed = await !Wallpaper.keep(file)
                if !hasFailed { (pictures, wallpaper) = (pictures + 1, .picture) }
            }
        }
    }

    private var backgrounds: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Background").font(TypeScale.label).foregroundStyle(theme.color(.secondary))
            HStack(spacing: 10) {
                ForEach(Wallpaper.allCases) { choice in
                    Button { if choice == .picture { isChoosing = true } else { wallpaper = choice } } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                ChatWallpaper(choice).id(choice == .picture ? pictures : 0)
                                if choice == .picture, wallpaper != .picture { Image(systemName: "photo.badge.plus").font(.system(size: 18)).foregroundStyle(theme.color(.text)) }
                            }
                            .frame(height: 74).frame(maxWidth: .infinity)
                            .background(theme.color(.code)).clipShape(.rounded(13))
                            .overlay { RoundedRectangle.rounded(13).strokeBorder(theme.color(wallpaper == choice ? .mark : .line), lineWidth: wallpaper == choice ? 2 : 1) }
                            Text(choice.title).font(TypeScale.label).foregroundStyle(theme.color(wallpaper == choice ? .text : .secondary))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.bare)
                    .accessibilityAddTraits(wallpaper == choice ? .isSelected : [])
                }
            }
            if hasFailed { Text("That picture could not be read").font(TypeScale.detail).foregroundStyle(theme.color(.red)) }
        }
    }

    @ViewBuilder private func sketch(_ choice: MessageLook) -> some View {
        if choice == .rows {
            VStack(alignment: .leading, spacing: 8) {
                ForEach([92.0, 64], id: \.self) { width in
                    HStack(spacing: 7) {
                        RoundedRectangle.rounded(5).fill(theme.color(.mark)).frame(width: 18, height: 18)
                        VStack(alignment: .leading, spacing: 4) { Capsule().fill(theme.color(.tertiary)).frame(width: 40, height: 5); Capsule().fill(theme.color(.faint)).frame(width: width, height: 5) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
        } else {
            VStack(spacing: 6) {
                UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 2, bottomTrailingRadius: 9, topTrailingRadius: 9).fill(theme.color(.faint)).frame(width: 84, height: 20).frame(maxWidth: .infinity, alignment: .leading)
                UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 9, bottomTrailingRadius: 2, topTrailingRadius: 9).fill(theme.color(.mine)).frame(width: 96, height: 20).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 12)
        }
    }
}

private struct NotificationsCard: View {
    let store: ChatStore
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "Notifications", about: "Kept by Mattermost, so they hold in its other apps too.") {
            Line(title: "Tell me about", about: "In every channel, unless it says otherwise") {
                Choice("Tell me about", [(.all, "All messages"), (.mention, "Mentions and chats"), (.none, "Nothing")], selection: bound(\.level))
            }
            toggle("Play a sound", "", \.hasSound)
            toggle("My first name counts as a mention", "", \.countsFirstName)
            toggle("@channel, @all and @here count too", "", \.countsEveryone)
            Line(title: "Banners and the lock screen", about: "Whether macOS shows what the app sends") {
                Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }.buttonStyle(QuietButtonStyle())
            }
        }
        .disabled(!store.hasSettings)
    }

    private func toggle(_ title: String, _ about: String, _ part: WritableKeyPath<OwnSettings, Bool>) -> some View {
        Line(title: title, about: about) { Toggle(title, isOn: bound(part)).labelsHidden().toggleStyle(.switch).tint(theme.color(.fillStart)).clickable() }
    }

    private func bound<Value>(_ part: WritableKeyPath<OwnSettings, Value>) -> Binding<Value> {
        .init { store.settings[keyPath: part] } set: { value in
            var new = store.settings
            new[keyPath: part] = value
            store.change(new)
        }
    }
}

private struct MacCard: View {
    @State private var opensAtLogin = LoginItem.isOn
    @State private var problem: String?
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "On this Mac") {
            Line(title: "Open at login", about: "So that messages reach you from the start") {
                Toggle("Open at login", isOn: .init(get: { opensAtLogin }, set: change)).labelsHidden().toggleStyle(.switch).tint(theme.color(.fillStart)).clickable()
            }
            if let problem { Text(problem).font(TypeScale.detail).foregroundStyle(theme.color(.red)) }
        }
    }

    private func change(_ isOn: Bool) {
        do {
            try LoginItem.set(isOn)
            problem = nil
        } catch {
            problem = "macOS did not allow it: \(error.localizedDescription) Move the app to Applications and try again."
        }
        opensAtLogin = LoginItem.isOn
    }
}

private struct AccountCard: View {
    let store: ChatStore
    let signOut: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "Account") {
            HStack(spacing: 14) {
                Face(id: store.me.id, name: store.me.name, picture: store.pictures.face(store.me.id), size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.me.name).font(TypeScale.title).foregroundStyle(theme.color(.text))
                    Text("@\(store.me.username) · \(store.account.host)").font(TypeScale.body).foregroundStyle(theme.color(.secondary)).textSelection(.enabled)
                }
                Spacer()
                Button("Sign out…", action: signOut).buttonStyle(QuietButtonStyle())
            }
            Text("Matter Moka \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
        }
    }
}
