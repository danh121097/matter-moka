import Foundation

/// Pictures from the clipboard, as files until they are sent.
public enum PastedPictures {
    private static let folder = URL.cachesDirectory.appending(path: "Matter Moka/Pasted")

    public static func keep(_ png: Data) throws -> URL {
        try keep(png, in: folder, at: .now)
    }

    static func keep(_ png: Data, in folder: URL, at date: Date) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        removeOld(in: folder, at: date)
        let name = "Picture \(date.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current)))"
        let temporary = folder.appending(path: ".\(UUID().uuidString)")
        do {
            try png.write(to: temporary, options: .withoutOverwriting)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            // Publish the whole file at once, without replacing an earlier paste in the same second.
            var file = folder.appending(path: "\(name).png"), number = 1
            while renamex_np(temporary.path, file.path, UInt32(RENAME_EXCL)) != 0 {
                guard errno == EEXIST else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
                number += 1
                file = folder.appending(path: "\(name) \(number).png")
            }
            return file
        } catch CocoaError.fileWriteFileExists {
            throw CocoaError(.fileWriteFileExists)
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
    }

    /// When the person signs out.
    static func removeAll() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// A message may wait a while for a connection, so they are kept for two weeks.
    private static func removeOld(in folder: URL, at date: Date) {
        let limit = date.addingTimeInterval(-14 * 24 * 3600)
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let made = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, made < limit { try? FileManager.default.removeItem(at: file) }
        }
    }
}
