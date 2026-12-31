import ChatCore
import Foundation
import Observation
import SettingsFeature
import SignInFeature
import SystemAccess

/// Which screen the window shows, and the session behind it.
@MainActor @Observable
final class AppModel {
    enum Screen {
        /// Reading the saved session.
        case starting
        case signIn(server: String, login: String, reason: String?)
        case chat(ChatStore)
    }

    enum Panel { case jump, people, channels, newChannel }

    private(set) var screen = Screen.starting
    /// What stands over the window; one at a time.
    var panel: Panel?
    /// The open page of the settings.
    var settings: SettingsTab?
    /// Something the person has to know, whatever screen it is.
    var problem: String?
    @ObservationIgnored var signedOut: () -> Void = {}
    @ObservationIgnored var notify: (ChatStore.Notice) -> Void = { _ in }

    private nonisolated static let session = "session"
    private static let lastServer = "lastServer"
    private static let lastLogin = "lastLogin"
    private let vault = SessionVault()
    private let defaults = UserDefaults.standard

    var store: ChatStore? { if case .chat(let store) = screen { store } else { nil } }

    // The sample channel can be built while AppKit prepares the window.
    private static var history: Task<[MessageRow], Never>?

    static func prepareSample() {
        guard let place = CommandLine.arguments.firstIndex(of: "--sample") else { return }
        let what = CommandLine.arguments.dropFirst(place + 1).first
        guard what != "sign-in" else { return }
        let count = what.flatMap(Int.init) ?? 10_000
        history = Task.detached(priority: .userInitiated) { ChatStore.sampleHistory(count) }
    }

    func start() {
        if let history = Self.history {
            let sample = ChatStore.sample(messages: nil)
            Task {
                let rows = await history.value
                Self.history = nil
                guard !history.isCancelled else { return }
                sample.fill(rows: rows)
                screen = .chat(sample)
                if SpeedCheck.isWanted { await SpeedCheck().run(on: sample) }
            }
            return
        }
        // Measurement opens and fills threads. Never let it reach a saved session.
        if SpeedCheck.isWanted {
            print("--measure requires a sample channel")
            exit(1)
        }
        // To look at the form without signing out of the app one uses.
        if CommandLine.arguments.contains("--sample") { return askToSignIn(nil) }
        Task {
            let vault = vault
            // The Keychain may ask the person first, which must not stop the window.
            let saved = await Task.detached { Result { try vault.load(Self.session) } }.value
            switch saved {
            case .success(let session?): open(session)
            case .success(nil): askToSignIn(nil)
            case .failure(let failure): askToSignIn("The saved session could not be read: \((failure as? SessionVault.Failure)?.message ?? "unknown error")")
            }
        }
    }

    /// Without "remember me" nothing is kept to sign in with, so the next start asks again.
    func finishSignIn(_ signedIn: SignedIn) {
        defaults.set(signedIn.remembers ? signedIn.login : nil, forKey: Self.lastLogin)
        if signedIn.remembers {
            do {
                try vault.save(signedIn.account, for: Self.session)
            } catch {
                problem = "You are signed in, but not for next time: \(error.message)"
            }
        } else {
            // Whatever was kept before is somebody's too.
            do { try vault.delete(Self.session) } catch { problem = error.message }
        }
        open(signedIn.account)
    }

    private func open(_ session: String) {
        do {
            let store = try ChatStore(account: session)
            defaults.set(store.account.host, forKey: Self.lastServer)
            store.notify = { [weak self] in self?.notify($0) }
            store.ended = { [weak self] in self?.ended(isExpired: $0) }
            screen = .chat(store)
        } catch {
            askToSignIn(error.message)
        }
    }

    private func askToSignIn(_ reason: String?) {
        screen = .signIn(server: defaults.string(forKey: Self.lastServer) ?? "", login: defaults.string(forKey: Self.lastLogin) ?? "", reason: reason)
    }

    /// Messages stay on this Mac when the server ended the session, and go when the person did.
    private func ended(isExpired: Bool) {
        do { try vault.delete(Self.session) } catch { problem = "You are signed out. \(error.message)" }
        if !isExpired { signedOut() }
        askToSignIn(isExpired ? "The server ended your session. Sign in again; your messages and drafts are still here." : nil)
    }

    // MARK: From the app

    func setActive(_ isActive: Bool) { store?.setActive(isActive) }
    func reconnect() { store?.reconnect() }
    func prepareToQuit() {
        Self.history?.cancel()
        store?.prepareToQuit()
    }

    func show(channel: String, thread: String) {
        store?.open(channel: channel)
        if !thread.isEmpty { store?.open(thread: thread) }
    }
}
