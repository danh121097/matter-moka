import Foundation
import Security

/// Keeps sessions on this Mac, each in a `SealedFile`. They were in the login Keychain once. That
/// asks for the password of the Mac after every update of an app without a team of Apple's, so it is
/// only used where there is no Secure Enclave, and what it still holds is moved out of it.
public struct SessionVault: Sendable {
    public struct Failure: Error, Equatable { public let message: String }

    private let service: String
    private let folder: URL
    private let usesFiles: Bool

    public init() { self.init(service: "Matter Moka session", folder: .applicationSupportDirectory.appending(path: "Matter Moka"), usesFiles: SealedFile.isPossible) }

    init(service: String, folder: URL, usesFiles: Bool) { (self.service, self.folder, self.usesFiles) = (service, folder, usesFiles) }

    private func file(_ key: String) -> SealedFile { SealedFile(url: folder.appending(path: "\(key).sealed")) }

    /// Says that the Keychain is not asked for this one any more. macOS may refuse to delete what an
    /// earlier build of the app put there, and without this mark it would sign the person in again
    /// after they have signed out.
    private func mark(_ key: String) -> URL { folder.appending(path: "\(key).moved") }
    private func hasMoved(_ key: String) -> Bool { FileManager.default.fileExists(atPath: mark(key).path) }

    /// Gives what the Keychain said to it.
    @discardableResult private func leaveKeychain(_ key: String) throws -> OSStatus {
        if !hasMoved(key) {
            try SealedFile.close(folder)
            try SealedFile.put(Data(), at: mark(key))
        }
        return SecItemDelete(query(key))
    }

    public func save(_ session: String, for key: String) throws(Failure) {
        guard usesFiles else { return try keepInKeychain(session, for: key) }
        do {
            // First, since an older session has no meaning from now on.
            try leaveKeychain(key)
            try file(key).write(Data(session.utf8))
        } catch {
            // Nor may an earlier one open next time.
            try? file(key).remove()
            throw Failure(message: "The session could not be written to this Mac.")
        }
    }

    /// `nil` when there is none.
    public func load(_ key: String) throws(Failure) -> String? {
        guard usesFiles else { return try fromKeychain(key) }
        let file = file(key)
        file.removeLeftovers()
        if let secret = try? file.read() {
            // A move that was interrupted ends here.
            if !hasMoved(key) { _ = try? leaveKeychain(key) }
            return String(decoding: secret, as: UTF8.self)
        }
        if hasMoved(key) {
            if file.exists { throw Failure(message: "This Mac cannot open it any more.") }
            return nil
        }
        guard let session = try fromKeychain(key) else {
            if file.exists { throw Failure(message: "This Mac cannot open it any more.") }
            return nil
        }
        // Out of the Keychain only when it can be read back from where it is now.
        if (try? file.write(Data(session.utf8))) != nil, (try? file.read()) == Data(session.utf8) { _ = try? leaveKeychain(key) } else { try? file.remove() }
        return session
    }

    /// From both places.
    public func delete(_ key: String) throws(Failure) {
        // The file first: on a full disk that makes room for the mark.
        let isGone = (try? file(key).remove()) != nil
        let status = usesFiles ? try? leaveKeychain(key) : SecItemDelete(query(key))
        guard isGone, let status else { throw Failure(message: "The saved session could not be removed from this Mac.") }
        if status != errSecItemNotFound, status != errSecSuccess { throw Failure(message: "An older one is still in the Keychain, where macOS does not let the app remove it. It is not used any more; you can delete “Matter Moka” in Keychain Access.") }
    }

    // MARK: The Keychain

    private func keepInKeychain(_ session: String, for key: String) throws(Failure) {
        let data = Data(session.utf8)
        let changed = SecItemUpdate(query(key), [kSecValueData: data] as CFDictionary)
        guard changed == errSecItemNotFound else { return try check(changed) }
        var item = query(key) as! [CFString: Any]
        item[kSecValueData] = data
        item[kSecAttrLabel] = "Matter Moka"
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    private func fromKeychain(_ key: String) throws(Failure) -> String? {
        var item = query(key) as! [CFString: Any]
        item[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (found as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    private func query(_ key: String) -> CFDictionary {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key] as CFDictionary
    }

    private func check(_ status: OSStatus) throws(Failure) {
        if status != errSecSuccess { throw Failure(message: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)") }
    }
}
