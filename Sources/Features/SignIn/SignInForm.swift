import ChatCore
import Foundation
import Observation

/// What the form ends with.
public struct SignedIn: Sendable {
    public let account: String
    public let login: String
    /// Whether the person stays signed in after the app was quit.
    public let remembers: Bool
}

/// What has been typed, and what the server says to it.
@MainActor @Observable
final class SignInForm {
    enum Field { case address, login, password, code }

    /// The server is looked for while its address is typed, so there is no page of its own for it.
    enum Step: Equatable { case server, person, code }

    var address: String { didSet { if address != oldValue { addressChanged() } } }
    var login = "" { didSet { problem = nil } }
    var password = "" { didSet { problem = nil } }
    var code = "" { didSet { codeChanged(from: oldValue) } }
    /// Stays signed in after the app was quit.
    var remembers = true
    private(set) var step = Step.server
    private(set) var server: ServerInfo?
    private(set) var problem: String?
    private(set) var isLooking = false
    private(set) var isEntering = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let done: (SignedIn) -> Void

    init(address: String, login: String = "", reason: String?, done: @escaping (SignedIn) -> Void) {
        (self.address, self.login, problem, self.done) = (address, login, reason, done)
    }

    /// The server from last time is looked for at once.
    func begin() {
        if step == .server, !address.isEmpty { look(after: .zero, isAsked: false) }
    }

    var canGo: Bool {
        guard !isEntering else { return false }
        return switch step {
        case .server: !isLooking && !address.allSatisfy(\.isWhitespace)
        case .person: !login.allSatisfy(\.isWhitespace) && !password.isEmpty
        case .code: !code.allSatisfy(\.isWhitespace)
        }
    }

    func go() {
        guard canGo else { return }
        if step == .server { look(after: .zero, isAsked: true) } else { enter() }
    }

    /// Back to the server from the name, and to the name from the code. Stops what is running.
    func back() {
        work?.cancel()
        (isEntering, isLooking, problem) = (false, false, nil)
        if step == .code { (step, code) = (.person, "") } else { (step, server, password) = (.server, nil, "") }
    }

    func show(_ found: ServerInfo) { (server, step) = (found, .person) }

    // MARK: The server

    private func addressChanged() {
        problem = nil
        // Not while it is only half a name.
        if address.contains(/[^.\s]\.[^.\s]{2,}/) || address.contains("localhost") {
            look(after: .milliseconds(700), isAsked: false)
        } else {
            work?.cancel()
            isLooking = false
        }
    }

    /// What was only tried while typing says nothing when it fails: the address may not be complete.
    private func look(after pause: Duration, isAsked: Bool) {
        work?.cancel()
        work = Task {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            isLooking = true
            do throws(SignIn.Refusal) {
                let found = try await SignIn.check(address)
                guard !Task.isCancelled else { return }
                if found.takesPassword {
                    show(found)
                } else {
                    problem = "\(found.host) does not take a password, only another way to sign in, which this app does not have."
                }
            } catch {
                guard !Task.isCancelled else { return }
                if isAsked { problem = error.message }
            }
            isLooking = false
        }
    }

    // MARK: The person

    /// Six digits are the whole code, so nobody has to press anything.
    private func codeChanged(from old: String) {
        problem = nil
        if code.count == 6, old.count < 6, code.allSatisfy(\.isNumber) { go() }
    }

    private func enter() {
        guard let server else { return }
        (isEntering, problem) = (true, nil)
        work = Task {
            let answer = await SignIn.enter(server, login: login, password: password, code: step == .code ? code : "")
            guard !Task.isCancelled else { return }
            isEntering = false
            switch answer {
            case .done(let account):
                (password, code) = ("", "")
                done(SignedIn(account: account, login: login, remembers: remembers))
            case .needsCode: step = .code
            case .failed(let message):
                if step == .code { code = "" }
                problem = message
            }
        }
    }
}
