import AppKit
import ChatCore
import Observation

/// Opens files of messages in Quick Look, where macOS shows pictures, films, PDFs and documents,
/// and saves them where the person says.
@MainActor @Observable
final class FileOpener {
    /// What Quick Look shows, and what else of the message can be turned to.
    var shown: URL?
    private(set) var all: [URL] = []
    /// The name of the file that is on its way.
    private(set) var waiting: String?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// The one that was clicked comes first; the other pictures of its message follow.
    func open(_ file: FileRow, of row: MessageRow? = nil, in store: ChatStore) {
        work?.cancel()
        waiting = file.name
        work = Task {
            do throws(FetchedFiles.Refusal) {
                let place = try await store.files.fetch(file)
                guard !Task.isCancelled else { return }
                (all, waiting, shown) = ([place], nil, place)
            } catch {
                guard !Task.isCancelled else { return }
                waiting = nil
                store.told = error.message
                return
            }
            guard file.kind == .image, let row else { return }
            var places: [URL] = []
            for other in row.files where other.kind == .image {
                guard let place = try? await store.files.fetch(other), !Task.isCancelled else { continue }
                places.append(place)
            }
            if !Task.isCancelled, shown != nil { all = places }
        }
    }

    /// Plays a film or a sound in the list. What macOS cannot play goes to Quick Look, which says so.
    func play(_ file: FileRow, of row: MessageRow, in store: ChatStore, on list: MessageListController?) {
        work?.cancel()
        waiting = file.name
        work = Task {
            do throws(FetchedFiles.Refusal) {
                let place = try await store.files.fetch(file)
                let canPlay = await InlinePlayer.canPlay(place)
                guard !Task.isCancelled else { return }
                waiting = nil
                if canPlay { list?.play(file, at: place) } else { open(file, of: row, in: store) }
            } catch {
                guard !Task.isCancelled else { return }
                waiting = nil
                store.told = error.message
            }
        }
    }

    func save(_ file: FileRow, in store: ChatStore) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let place = panel.url else { return }
        waiting = file.name
        Task {
            do throws(FetchedFiles.Refusal) {
                let fetched = try await store.files.fetch(file)
                let outcome = await Task.detached { Result { () throws(FetchedFiles.Refusal) in try FetchedFiles.copy(fetched, to: place) } }.value
                try outcome.get()
                store.told = "Saved \(place.lastPathComponent)"
            } catch {
                store.told = error.message
            }
            waiting = nil
        }
    }
}
