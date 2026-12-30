import Foundation
import Testing
@testable import SystemAccess

/// In a folder and under a Keychain name of their own, which no app uses, and gone afterwards.
struct SessionVaultTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let service = "Matter Moka test \(UUID().uuidString)"
    private var file: URL { folder.appending(path: "session.sealed") }

    private func vault(usesFiles: Bool = true) -> SessionVault { SessionVault(service: service, folder: folder, usesFiles: usesFiles) }
    private func clean() {
        try? vault(usesFiles: false).delete("session")
        try? FileManager.default.removeItem(at: folder)
    }

    @Test(arguments: [true, false]) func aSessionIsKeptChangedAndRemoved(usesFiles: Bool) throws {
        let vault = vault(usesFiles: usesFiles)
        defer { clean() }
        #expect(try vault.load("session") == nil)
        try vault.save("one", for: "session")
        try vault.save("two", for: "session")
        #expect(try vault.load("session") == "two")
        #expect(FileManager.default.fileExists(atPath: file.path) == usesFiles)
        try vault.delete("session")
        #expect(try vault.load("session") == nil)
        try vault.delete("session")
    }

    @Test func theFileSaysNothingAndIsClosedToOthers() throws {
        defer { clean() }
        try vault().save("a-very-secret-token", for: "session")
        #expect(try Data(contentsOf: file).range(of: Data("secret".utf8)) == nil)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) .sorted() == ["session.moved", "session.sealed"])
        #expect(try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
    }

    @Test func aChangedFileIsRefusedAndASignInReplacesIt() throws {
        defer { clean() }
        try vault().save("one", for: "session")
        var bytes = try Data(contentsOf: file)
        let place = try #require(bytes.indices.last { bytes[$0] != 0 && $0 < bytes.count - 60 })
        bytes[place] ^= 0xFF
        try bytes.write(to: file)
        #expect(throws: SessionVault.Failure.self) { try vault().load("session") }
        try vault().save("two", for: "session")
        #expect(try vault().load("session") == "two")
    }

    /// macOS does not always let an updated app delete what an earlier build kept there.
    @Test func whatStaysInTheKeychainNeverComesBack() throws {
        defer { clean() }
        try vault(usesFiles: false).save("old", for: "session")
        try vault().save("new", for: "session")
        try vault(usesFiles: false).save("old", for: "session")
        #expect(try vault().load("session") == "new")
        try vault().delete("session")
        try vault(usesFiles: false).save("old", for: "session")
        #expect(try vault().load("session") == nil)
    }

    @Test func aMoveThatWasInterruptedIsFinished() throws {
        defer { clean() }
        try vault().save("kept", for: "session")
        try FileManager.default.removeItem(at: folder.appending(path: "session.moved"))
        try vault(usesFiles: false).save("kept", for: "session")
        // As a crash leaves it: half of another file, and an item in both places.
        try Data("half".utf8).write(to: folder.appending(path: ".session.sealed.ABC"))
        #expect(try vault().load("session") == "kept")
        #expect(try vault(usesFiles: false).load("session") == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["session.moved", "session.sealed"])
    }

    @Test func aBrokenFileDoesNotHideWhatTheKeychainStillHas() throws {
        defer { clean() }
        try vault(usesFiles: false).save("old", for: "session")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: file)
        #expect(try vault().load("session") == "old")
        #expect(try vault().load("session") == "old")
    }

    @Test func whatTheKeychainHeldMovesOutOfIt() throws {
        defer { clean() }
        try vault(usesFiles: false).save("old", for: "session")
        #expect(try vault().load("session") == "old")
        #expect(try vault(usesFiles: false).load("session") == nil)
        #expect(try vault().load("session") == "old")
        // Signing out leaves nothing to come back.
        try vault().delete("session")
        #expect(try vault().load("session") == nil)
    }
}
