import AppKit
import ChatCore
import DesignSystem
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// What others see of the person.
struct ProfileCards: View {
    let store: ChatStore

    var body: some View {
        PictureCard(store: store)
        if let profile = store.mine.profile { ProfileForm(mine: store.mine, profile: profile) }
    }
}

private struct PictureCard: View {
    let store: ChatStore
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "Picture") {
            HStack(spacing: 18) {
                Face(id: store.me.id, name: store.me.name, picture: store.pictures.face(store.me.id), size: 76)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button("Choose a picture…", action: choose).buttonStyle(QuietButtonStyle())
                        Button("Remove") { store.mine.removePicture() }.buttonStyle(QuietButtonStyle())
                    }
                    .disabled(store.mine.outcome(of: .picture) == .waiting)
                    OutcomeNote(outcome: store.mine.outcome(of: .picture), done: "That is you now")
                }
            }
            .moves(Movement.quick, value: store.mine.outcome(of: .picture))
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .webP]
        panel.message = "Choose a picture of yourself"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let mine = store.mine
        Task {
            guard let picture = await Task.detached(operation: { Self.small(file) }).value else { return mine.refuse(.picture, "That file is not a picture the app can read.") }
            mine.setPicture(picture, name: "picture.png")
        }
    }

    /// Mattermost shows no more than 128 points, and a photo has millions.
    private nonisolated static func small(_ file: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, nil)
        return CGImageDestinationFinalize(to) ? data as Data : nil
    }
}

private struct ProfileForm: View {
    let mine: AccountStore
    let profile: Profile
    @State private var new: Profile
    @State private var password = ""
    @State private var waitsForMail: String?
    @FocusState private var focus: Field?

    private enum Field { case first, last, username, nickname, position, email, password }

    init(mine: AccountStore, profile: Profile) {
        (self.mine, self.profile) = (mine, profile)
        _new = State(initialValue: profile)
    }

    private var asksPassword: Bool { new.email != profile.email }
    private var canSave: Bool {
        new != profile && !new.username.isEmpty && new.email.contains("@") && (!asksPassword || !password.isEmpty) && mine.outcome(of: .profile) != .waiting
    }

    var body: some View {
        Card(title: "About you", about: "Everybody on the server sees this.") {
            VStack(spacing: 14) {
                Group {
                    HStack(spacing: 14) {
                        field("First name", "person", $new.firstName, .first)
                        field("Last name", "person", $new.lastName, .last)
                    }
                    HStack(spacing: 14) {
                        field("Username", "at", $new.username, .username)
                        field("Nickname", "quote.bubble", $new.nickname, .nickname)
                    }
                    field("Position", "briefcase", $new.position, .position)
                    field("Email", "envelope", $new.email, .email).disabled(profile.isFromElsewhere)
                    if asksPassword {
                        LabelledField("Your password, to change the address", symbol: "lock", isFocused: focus == .password) { SecureField("", text: $password).focused($focus, equals: .password) }
                            .transition(.offset(y: -8).combined(with: .opacity))
                    }
                }
                .disabled(mine.outcome(of: .profile) == .waiting)
                HStack(spacing: 14) {
                    OutcomeNote(outcome: mine.outcome(of: .profile), done: waitsForMail.map { "Saved. Open the mail sent to \($0) to use that address." } ?? "Saved")
                    Spacer(minLength: 0)
                    if new != profile { Button("Undo") { (new, password) = (profile, "") }.buttonStyle(QuietButtonStyle()) }
                    Button("Save") { mine.save(new, password: password) }.buttonStyle(MainButtonStyle()).disabled(!canSave)
                }
            }
            .moves(Movement.morph, value: asksPassword)
            .moves(Movement.quick, value: mine.outcome(of: .profile))
        }
        .onChange(of: profile) { old, now in
            // From another device. What is being typed stays.
            if new == old { new = now }
        }
        .onChange(of: mine.outcome(of: .profile)) {
            guard mine.outcome(of: .profile) == .done else { return }
            // Some servers take a new address only once its mail was answered.
            waitsForMail = new.email != profile.email ? new.email : nil
            (new, password) = (profile, "")
        }
    }

    private func field(_ label: String, _ symbol: String, _ text: Binding<String>, _ field: Field) -> some View {
        LabelledField(label, symbol: symbol, isFocused: focus == field) { TextField("", text: text).focused($focus, equals: field) }
    }
}
