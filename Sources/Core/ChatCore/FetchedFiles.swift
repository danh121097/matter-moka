import ChatBridge
import Foundation

/// Files of messages, fetched to look at them or to save them. They are kept until the app quits.
@MainActor
public final class FetchedFiles {
    public struct Refusal: Error, Equatable { public let message: String }

    weak var workspace: Workspace?
    private var waiting: [String: [CheckedContinuation<URL, any Error>]] = [:]
    private var here: [String: URL] = [:]
    private static let folder = URL.cachesDirectory.appending(path: "Matter Moka/Opened")

    /// The file on this Mac.
    public func fetch(_ file: FileRow) async throws(Refusal) -> URL {
        if let place = file.localPath { return place }
        if let place = here[file.id], FileManager.default.fileExists(atPath: place.path) { return place }
        guard let workspace else { throw Refusal(message: "There is no connection to the server.") }
        // Each has a folder of its own, so that two of the same name keep their names.
        let folder = Self.folder.appending(path: file.id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            throw Refusal(message: "There is no room for the file on this Mac.")
        }
        do {
            return try await withCheckedThrowingContinuation { answer in
                waiting[file.id, default: []].append(answer)
                if waiting[file.id]?.count == 1 { workspace.fetch(fileId: file.id, folder: folder.path, name: file.name) }
            }
        } catch {
            throw error as? Refusal ?? Refusal(message: "The file could not be fetched.")
        }
    }

    /// Copies a fetched file to where the person wants it, over one that is there: the panel has asked.
    public nonisolated static func copy(_ file: URL, to place: URL) throws(Refusal) {
        let files = FileManager.default
        do {
            if files.fileExists(atPath: place.path) {
                let new = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place, create: true).appending(path: place.lastPathComponent)
                try files.copyItem(at: file, to: new)
                _ = try files.replaceItemAt(place, withItemAt: new)
            } else {
                try files.copyItem(at: file, to: place)
            }
        } catch {
            throw Refusal(message: "The file could not be saved: \(error.localizedDescription)")
        }
    }

    /// Files that went from this Mac do not come back over the network.
    func adopt(_ files: [String: String]) {
        for (new, old) in files where old.hasPrefix("local:") { here[new] = URL(filePath: String(old.dropFirst(6))) }
    }

    func take(_ id: String, path: String?, reason: String) {
        let answers = waiting.removeValue(forKey: id) ?? []
        if let path {
            let place = URL(filePath: path)
            here[id] = place
            answers.forEach { $0.resume(returning: place) }
        } else {
            answers.forEach { $0.resume(throwing: Refusal(message: reason)) }
        }
    }

    /// Nobody waits for an answer that does not come any more.
    func end() {
        let answers = waiting.values.flatMap(\.self)
        waiting = [:]
        here = [:]
        answers.forEach { $0.resume(throwing: Refusal(message: "The session is over.")) }
        if FileManager.default.fileExists(atPath: Self.folder.path) { try? FileManager.default.removeItem(at: Self.folder) }
    }
}
