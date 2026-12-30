import ChatBridge
import Foundation
import Observation

/// The person's own account, for the pages that change it.
@MainActor @Observable
public final class AccountStore {
    /// How a form stands. The server has the last word, so nothing counts as saved before it said so.
    public enum Outcome: Equatable, Sendable {
        case idle, waiting, done
        case refused(String)
    }

    /// `nil` until the server has sent it.
    public private(set) var profile: Profile?
    /// `nil` until asked for and answered.
    public private(set) var devices: [Device]?
    /// Why they did not come.
    public private(set) var devicesFailed: String?
    public private(set) var apps: [AllowedApp]?
    /// What an authenticator app needs, while it is being set up.
    public private(set) var key: MfaKey?
    private var outcomes: [AccountTask: Outcome] = [:]
    @ObservationIgnored private weak var workspace: Workspace?

    init(profile: Profile? = nil) { self.profile = profile }

    func use(_ workspace: Workspace?) { self.workspace = workspace }

    public func outcome(of task: AccountTask) -> Outcome { outcomes[task] ?? .idle }

    // MARK: What the person does

    /// The password is only needed for a new address.
    public func save(_ profile: Profile, password: String) {
        outcomes[.profile] = .waiting
        workspace?.saveProfile(profile: profile, password: password)
    }

    public func setPicture(_ image: Data, name: String) {
        outcomes[.picture] = .waiting
        workspace?.setPicture(image: image, fileName: name)
    }

    public func removePicture() {
        outcomes[.picture] = .waiting
        workspace?.removePicture()
    }

    /// Something was wrong before the server was even asked.
    public func refuse(_ task: AccountTask, _ reason: String) { outcomes[task] = .refused(reason) }

    public func changePassword(from current: String, to new: String) {
        outcomes[.password] = .waiting
        workspace?.changePassword(current: current, new: new)
    }

    public func setUpMfa() {
        outcomes[.mfa] = .waiting
        workspace?.askForMfaKey()
    }

    public func turnOnMfa(code: String) {
        outcomes[.mfa] = .waiting
        workspace?.setMfa(code: code)
    }

    public func turnOffMfa() {
        outcomes[.mfa] = .waiting
        workspace?.setMfa(code: "")
    }

    public func loadSecurity() {
        devicesFailed = nil
        workspace?.loadSecurity()
    }

    public func signOut(_ device: Device) { workspace?.signOutDevice(id: device.id) }
    public func forget(_ app: AllowedApp) { workspace?.forgetApp(id: app.id) }

    /// The page was left: a key is a secret and is not kept, nor is what a form said.
    public func leave() {
        key = nil
        outcomes = [:]
    }

    // MARK: What the core says

    func take(_ profile: Profile) { self.profile = profile }
    func take(_ devices: [Device]) { (self.devices, devicesFailed) = (devices, nil) }
    func take(_ apps: [AllowedApp]) { self.apps = apps }

    /// Not when the page was left meanwhile.
    func take(_ key: MfaKey) {
        guard outcomes[.mfa] == .waiting else { return }
        self.key = key
        outcomes[.mfa] = .idle
    }

    /// Another device may have made the change; then no form waits for it.
    func changed(_ task: AccountTask) {
        if task == .mfa { key = nil }
        if outcomes[task] == .waiting { outcomes[task] = .done }
    }

    func refused(_ task: AccountTask, _ reason: String) {
        if let outcome = outcomes[task], outcome == .waiting || outcome == .done { outcomes[task] = .refused(reason) }
    }

    func failed(_ reason: String) { devicesFailed = reason }
}
