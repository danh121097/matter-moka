import CryptoKit
import Foundation

/// A secret in a file that only this Mac can open: its key is made in the Secure Enclave and never
/// leaves it. A copy of the file is worth nothing on another Mac.
struct SealedFile {
    struct Broken: Error {}

    private struct Content: Codable {
        /// What the Secure Enclave knows its key by. It is not the key.
        let chipKey: Data
        let otherKey: Data
        let box: Data
    }

    let url: URL
    static var isPossible: Bool { SecureEnclave.isAvailable }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func write(_ secret: Data) throws {
        let chip = try SecureEnclave.P256.KeyAgreement.PrivateKey(), other = P256.KeyAgreement.PrivateKey()
        let key = Self.key(try other.sharedSecretFromKeyAgreement(with: chip.publicKey))
        guard let box = try AES.GCM.seal(secret, using: key, authenticating: purpose).combined else { throw Broken() }
        let bytes = try PropertyListEncoder().encode(Content(chipKey: chip.dataRepresentation, otherKey: other.publicKey.rawRepresentation, box: box))
        try Self.close(folder)
        removeLeftovers()
        let new = folder.appending(path: "\(leftover)\(UUID().uuidString)")
        do {
            try Self.put(bytes, at: new)
            guard rename(new.path, url.path) == 0 else { throw Self.reason }
        } catch {
            unlink(new.path)
            throw error
        }
    }

    private var folder: URL { url.deletingLastPathComponent() }
    private var leftover: String { ".\(url.lastPathComponent)." }

    /// What a crash left of a file that was being written. There is a whole secret in it.
    func removeLeftovers() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(leftover) { unlink(folder.appending(path: name).path) }
    }

    /// Makes the folder, for this person only, also when it was there already.
    static func close(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    /// Foundation sets who may read a file only after it is written, so this asks the system itself.
    /// On the disk before it returns: a file that takes the place of another must be whole.
    static func put(_ bytes: Data, at url: URL) throws {
        let file = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard file >= 0 else { throw reason }
        defer { Darwin.close(file) }
        try bytes.withUnsafeBytes { all in
            var written = 0
            while written < all.count {
                let count = Darwin.write(file, all.baseAddress! + written, all.count - written)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw reason }
                written += count
            }
        }
        guard fcntl(file, F_FULLFSYNC) == 0 || fsync(file) == 0 else { throw reason }
    }

    private static var reason: POSIXError { POSIXError(.init(rawValue: errno) ?? .EIO) }

    func read() throws -> Data {
        let content = try PropertyListDecoder().decode(Content.self, from: Data(contentsOf: url))
        let chip = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: content.chipKey)
        let key = Self.key(try chip.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(rawRepresentation: content.otherKey)))
        return try AES.GCM.open(AES.GCM.SealedBox(combined: content.box), using: key, authenticating: purpose)
    }

    func remove() throws {
        removeLeftovers()
        if exists { try FileManager.default.removeItem(at: url) }
    }

    /// Ties what is inside to the name of the file.
    private var purpose: Data { Data(url.lastPathComponent.utf8) }

    private static func key(_ shared: SharedSecret) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: Data("Matter Moka sealed file".utf8), outputByteCount: 32)
    }
}
