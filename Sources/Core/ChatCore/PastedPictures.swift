import Foundation

/// Pictures from the clipboard, as files until they are sent.
public enum PastedPictures {
    private static let folder = URL.cachesDirectory.appending(path: "Matter Moka/Pasted")

    public static func keep(_ png: Data) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        removeOld()
        let name = "Picture \(Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))).png"
        let file = folder.appending(path: name)
        try png.write(to: file, options: .atomic)
        return file
    }

    /// When the person signs out.
    static func removeAll() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// A message may wait a while for a connection, so they are kept for two weeks.
    private static func removeOld() {
        let limit = Date.now.addingTimeInterval(-14 * 24 * 3600)
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let made = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, made < limit { try? FileManager.default.removeItem(at: file) }
        }
    }
}
