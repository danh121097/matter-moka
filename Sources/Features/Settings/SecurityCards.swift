import AppKit
import ChatCore
import DesignSystem
import SwiftUI

/// How the person signs in, and where they are signed in.
struct SecurityCards: View {
    let mine: AccountStore

    var body: some View {
        Group {
            if let profile = mine.profile {
                PasswordCard(mine: mine, profile: profile)
                MfaCard(mine: mine, isOn: profile.hasMfa)
            }
            DevicesCard(mine: mine)
            if let apps = mine.apps, !apps.isEmpty { AppsCard(mine: mine, apps: apps) }
        }
        .onAppear(perform: mine.loadSecurity)
    }
}

private struct PasswordCard: View {
    let mine: AccountStore
    let profile: Profile
    @State private var current = ""
    @State private var new = ""
    @State private var again = ""
    @FocusState private var focus: Int?

    private var canChange: Bool { !current.isEmpty && !new.isEmpty && new == again && mine.outcome(of: .password) != .waiting }

    private var about: String {
        if profile.isFromElsewhere { return "Another service signs you in, so the password is changed there." }
        guard profile.passwordChangedMs > 0 else { return "" }
        return "Last changed on \(Date(timeIntervalSince1970: Double(profile.passwordChangedMs) / 1000).formatted(date: .long, time: .omitted))"
    }

    var body: some View {
        Card(title: "Password", about: about) {
            if !profile.isFromElsewhere {
                VStack(spacing: 14) {
                    field("Password now", $current, 0)
                    HStack(spacing: 14) {
                        field("New password", $new, 1)
                        field("New password again", $again, 2)
                    }
                    HStack(spacing: 14) {
                        if !again.isEmpty, new != again, focus != 2 { OutcomeNote(outcome: .refused("The two new ones are different."), done: "") } else { OutcomeNote(outcome: mine.outcome(of: .password), done: "Changed") }
                        Spacer(minLength: 0)
                        Button("Change password") { mine.changePassword(from: current, to: new) }.buttonStyle(MainButtonStyle()).disabled(!canChange)
                    }
                }
                .moves(Movement.quick, value: mine.outcome(of: .password))
                .onChange(of: mine.outcome(of: .password)) { if mine.outcome(of: .password) == .done { (current, new, again) = ("", "", "") } }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ index: Int) -> some View {
        LabelledField(label, symbol: "lock", isFocused: focus == index) { SecureField("", text: text).focused($focus, equals: index) }
    }
}

private struct MfaCard: View {
    let mine: AccountStore
    let isOn: Bool
    @State private var code = ""
    @State private var isTurningOff = false
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "Two-step sign-in", about: "A code from an app on your phone, besides the password.") {
            VStack(alignment: .leading, spacing: 14) {
                Line(title: isOn ? "On" : "Off", about: isOn ? "Signing in asks for a code" : "The password alone is enough") {
                    if isOn {
                        Button("Turn off…") { isTurningOff = true }.buttonStyle(QuietButtonStyle())
                    } else if mine.key == nil {
                        Button("Set up", action: mine.setUpMfa).buttonStyle(QuietButtonStyle())
                    }
                }
                .disabled(mine.outcome(of: .mfa) == .waiting)
                if let key = mine.key { setUp(key).transition(.offset(y: -8).combined(with: .opacity)) }
                OutcomeNote(outcome: mine.outcome(of: .mfa), done: isOn ? "Two-step sign-in is on" : "Two-step sign-in is off")
            }
            .moves(Movement.morph, value: mine.key == nil)
            .moves(Movement.quick, value: mine.outcome(of: .mfa))
        }
        .asks($isTurningOff) {
            Question("Turn off two-step sign-in?", "Whoever knows your password can then sign in as you.", symbol: "lock.open", action: "Turn off", run: mine.turnOffMfa)
        }
    }

    private func setUp(_ key: MfaKey) -> some View {
        HStack(alignment: .top, spacing: 20) {
            if let picture = Data(base64Encoded: key.picture).flatMap({ NSImage(data: $0) }) {
                Image(nsImage: picture).interpolation(.none).resizable().frame(width: 148, height: 148).padding(8).background(.white, in: .rounded(14))
                    .accessibilityLabel("A code to scan with your authenticator app")
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Scan it with your authenticator app, or type this key:").font(TypeScale.body).foregroundStyle(theme.color(.secondary))
                Text(key.key).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(theme.color(.text)).textSelection(.enabled)
                LabelledField("Code from the app", symbol: "key", isFocused: isTyping) { TextField("", text: $code, prompt: Text("000000")).focused($isTyping) }
                Button("Turn on") { mine.turnOnMfa(code: code.filter(\.isNumber)) }.buttonStyle(MainButtonStyle()).disabled(code.filter(\.isNumber).count < 6)
            }
        }
        .onDisappear { code = "" }
    }
}

private struct DevicesCard: View {
    let mine: AccountStore
    @State private var leaving: Device?
    @Environment(\.theme) private var theme

    var body: some View {
        Card(title: "Where you are signed in", about: "Sign out what you do not know, and change your password.") {
            if let devices = mine.devices {
                VStack(spacing: 6) {
                    ForEach(devices, id: \.id) { device in
                        HStack(spacing: 12) {
                            Image(systemName: device.isMobile ? "iphone" : "laptopcomputer").font(.system(size: 16)).foregroundStyle(theme.color(.secondary)).frame(width: 26)
                            Line(title: device.name.isEmpty ? "Unknown device" : device.name, about: "Last active \(Date(timeIntervalSince1970: Double(device.lastMs) / 1000).formatted(.relative(presentation: .named)))") {
                                Button("Sign out…") { leaving = device }.buttonStyle(QuietButtonStyle())
                            }
                        }
                    }
                }
                .moves(Movement.morph, value: devices)
            }
            if let reason = mine.devicesFailed {
                FailedNote(reason: reason, retry: mine.loadSecurity)
            } else if mine.devices == nil {
                ProgressView().controlSize(.small)
            }
        }
        .asks($leaving) { device in
            Question("Sign out \(device.name)?", "It has to sign in again. Mattermost does not say which one is this Mac.", symbol: "laptopcomputer.slash", action: "Sign out") { mine.signOut(device) }
        }
    }
}

private struct AppsCard: View {
    let mine: AccountStore
    let apps: [AllowedApp]

    var body: some View {
        Card(title: "Apps that may act for you") {
            VStack(spacing: 6) {
                ForEach(apps, id: \.id) { app in
                    Line(title: app.name, about: app.about) { Button("Take back") { mine.forget(app) }.buttonStyle(QuietButtonStyle()) }
                }
            }
            .moves(Movement.morph, value: apps)
        }
    }
}
