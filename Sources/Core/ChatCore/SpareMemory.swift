import Darwin
import Foundation

/// Pictures and long channels take much memory for a moment. What is free after that stays with the
/// app in small pieces unless it is given back.
@MainActor
enum SpareMemory {
    private static var work: Task<Void, Never>?

    /// In a moment. Whoever asks meanwhile does not put it off: while pictures kept coming, it once
    /// never happened, and hundreds of megabytes stayed.
    static func giveBack() {
        guard work == nil else { return }
        work = Task {
            try? await Task.sleep(for: .seconds(2))
            work = nil
            await Task.detached(priority: .utility) { _ = malloc_zone_pressure_relief(nil, 0) }.value
        }
    }
}
