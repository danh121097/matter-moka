import ChatCore
import DesignSystem
import SwiftUI

/// The first screen, all of it on one card: the server, and once it is found, who one is.
public struct SignInScreen: View {
    @State private var form: SignInForm
    @FocusState private var focus: SignInForm.Field?

    /// `reason` says why somebody who was signed in is here again.
    public init(server: String, login: String = "", reason: String?, done: @escaping (SignedIn) -> Void) {
        self.init(form: SignInForm(address: server, login: login, reason: reason, done: done))
    }

    init(form: SignInForm) { _form = State(initialValue: form) }

    public var body: some View {
        ZStack {
            SignInScenery().ignoresSafeArea().accessibilityHidden(true)
            Color.clear.contentShape(.rect).windowGrip()
            SignInCard(form: form, focus: $focus)
        }
        // The same colours for everybody: no theme has been chosen before one is in.
        .environment(\.theme, .blue)
        .preferredColorScheme(.dark)
        .moves(Movement.morph, value: form.step)
        .moves(Movement.morph, value: form.problem)
        .onAppear(perform: form.begin)
        .onChange(of: form.step, initial: true) { focus = form.step == .server ? .address : form.step == .code ? .code : form.login.isEmpty ? .login : .password }
        .onChange(of: form.problem) { if let problem = form.problem { AccessibilityNotification.Announcement(problem).post() } }
    }
}

/// The colours of this screen, which is dark for everybody.
private enum Paint {
    static let ink = Color(red: 0.05, green: 0.07, blue: 0.16)
    static let text = Color.white
    static let quiet = Color(red: 0.77, green: 0.81, blue: 0.93)
    static let field = Color(red: 0.1, green: 0.115, blue: 0.19)
    static let line = Color.white.opacity(0.16)
}

/// The form.
private struct SignInCard: View {
    @Bindable var form: SignInForm
    @FocusState.Binding var focus: SignInForm.Field?

    var body: some View {
        VStack(spacing: 0) {
            Logo(size: 72).padding(.bottom, 22)
            Text(title).font(.system(size: 32, weight: .bold)).tracking(-0.6).foregroundStyle(Paint.text).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
            subtitle.font(.system(size: 14)).foregroundStyle(Paint.quiet).padding(.top, 7).padding(.bottom, 26)
            VStack(spacing: 12) { fields }
            if let problem = form.problem { ProblemNote(problem).padding(.top, 12).transition(.offset(y: -6).combined(with: .opacity)) }
            if form.step == .person { choices.padding(.horizontal, 4).padding(.top, 14).transition(.opacity) }
            Button(action: go) {
                HStack(spacing: 9) {
                    if isBusy { ProgressView().controlSize(.small).environment(\.colorScheme, .light).transition(.opacity) }
                    Text(action).contentTransition(.opacity)
                }
                .animation(Movement.quick, value: isBusy)
            }
                .buttonStyle(GoButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(isBusy)
                .padding(.top, 20)
            if form.step == .code {
                Button("Back") { form.back() }.buttonStyle(.bare).font(TypeScale.bodyStrong).foregroundStyle(Paint.text).keyboardShortcut(.cancelAction).padding(.top, 16)
            }
        }
        .frame(width: 330)
    }

    @ViewBuilder private var subtitle: some View {
        if let server = form.server, form.step == .person {
            // The whole of it is the way back, so that there is one thing less to read.
            Button(action: form.back) {
                HStack(spacing: 6) {
                    Text(server.host).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "pencil").font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(.bare).help("Change the server").accessibilityLabel("\(server.host), change the server")
        } else {
            Text(form.step == .code ? "Enter the code from your authenticator app" : "Type your team's address, or paste any link")
        }
    }

    private var isBusy: Bool { form.isEntering || form.isLooking && form.step == .server }

    /// What is missing gets the cursor, so the button never has to look switched off.
    private func go() {
        if form.canGo { return form.go() }
        focus = form.step == .server ? .address : form.step == .code ? .code : form.login.allSatisfy(\.isWhitespace) ? .login : .password
    }

    private var choices: some View {
        HStack {
            Toggle("Remember me", isOn: $form.remembers).toggleStyle(.checkbox).font(TypeScale.body).tint(.white.opacity(0.9)).foregroundStyle(Paint.quiet).clickable()
            Spacer()
            if let page = form.server.flatMap({ URL(string: $0.resetPage) }) {
                Link("Forgot password?", destination: page).clickable().font(TypeScale.body).foregroundStyle(Paint.quiet)
            }
        }
    }

    private var title: String { form.step == .code ? "One more step" : form.step == .person ? "Welcome back" : "Matter Moka" }

    private var action: String {
        if form.isEntering { return "Signing in…" }
        return form.step == .server ? form.isLooking ? "Looking for it…" : "Continue" : form.step == .code ? "Confirm" : "Sign in"
    }

    @ViewBuilder private var fields: some View {
        switch form.step {
        case .server:
            FieldRow("Server", "globe", hint: form.address.isEmpty ? "chat.example.com" : "", isFocused: focus == .address) {
                TextField("", text: $form.address).focused($focus, equals: .address).textContentType(.URL).autocorrectionDisabled()
            }
        case .person:
            FieldRow("Account", "person", hint: form.login.isEmpty ? "Email or username" : "", isFocused: focus == .login) {
                TextField("", text: $form.login).focused($focus, equals: .login).textContentType(.username).autocorrectionDisabled()
            }
            FieldRow("Password", "lock", hint: form.password.isEmpty ? "Password" : "", isFocused: focus == .password) {
                SecureField("", text: $form.password).focused($focus, equals: .password).textContentType(.password)
            }
        case .code:
            FieldRow("Code", "key", hint: form.code.isEmpty ? "Six digits" : "", isFocused: focus == .code) {
                TextField("", text: $form.code).focused($focus, equals: .code).textContentType(.oneTimeCode)
                    .font(.system(size: 19, weight: .semibold).monospacedDigit()).tracking(5)
            }
        }
    }
}

/// One line of the form. `hint` stands there while nothing is typed.
private struct FieldRow<Field: View>: View {
    private let label: String
    private let symbol: String
    private let hint: String
    private let isFocused: Bool
    private let field: Field

    init(_ label: String, _ symbol: String, hint: String, isFocused: Bool, @ViewBuilder field: () -> Field) {
        (self.label, self.symbol, self.hint, self.isFocused, self.field) = (label, symbol, hint, isFocused, field())
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).symbolVariant(isFocused ? .fill : .none).font(.system(size: 14, weight: .medium)).foregroundStyle(isFocused ? Paint.text : Paint.quiet.opacity(0.7)).frame(width: 20).accessibilityHidden(true)
            HStack(spacing: 8) { field.textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(Paint.text).tint(.white).accessibilityLabel(label) }
                .background(alignment: .leading) {
                    // The box of macOS has a grey of its own for this, too dark for this ground.
                    Text(hint).font(.system(size: 15)).foregroundStyle(Paint.quiet.opacity(0.75)).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                }
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
        .background(Paint.field, in: Capsule())
        .overlay { Capsule().strokeBorder(isFocused ? .white.opacity(0.75) : Paint.line, lineWidth: isFocused ? 1.5 : 1) }
        .animation(Movement.quick, value: isFocused)
    }
}

private struct GoButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Paint.ink)
            .frame(maxWidth: .infinity).frame(height: 50)
            .background(.white.opacity(isEnabled ? isHovered ? 1 : 0.94 : 0.75), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
            .clickable()
            .animation(Movement.quick, value: isHovered)
            .moves(Movement.press, value: configuration.isPressed)
    }
}

private struct ProblemNote: View {
    private let words: String
    @Environment(\.theme) private var theme

    init(_ words: String) { self.words = words }

    var body: some View {
        Label(words, systemImage: "exclamationmark.circle.fill")
            .font(TypeScale.body)
            .foregroundStyle(theme.color(.red))
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.color(.redGround), in: .rounded(13))
    }
}
