import Foundation

/// Carries what the core says to the main actor, in order. However much comes while the main
/// actor is busy, it is handed over in one go.
final class Mailbox<Letter: Sendable>: Sendable {
    private struct Contents {
        var letters: [Letter] = []
        var isOnItsWay = false
    }

    private let contents = LockedValue(Contents())
    private let deliver: @MainActor ([Letter]) -> Void

    init(deliver: @escaping @MainActor ([Letter]) -> Void) { self.deliver = deliver }

    func post(_ letters: [Letter]) {
        let isFirst = contents.with {
            $0.letters += letters
            defer { $0.isOnItsWay = true }
            return !$0.isOnItsWay
        }
        guard isFirst else { return }
        DispatchQueue.main.async { [self] in
            let all = contents.with {
                defer { $0 = Contents() }
                return $0.letters
            }
            MainActor.assumeIsolated { deliver(all) }
        }
    }
}
