import Foundation

/// Finds names by any part of them, with or without Vietnamese marks. What starts with the words
/// comes first.
public enum NameSearch {
    public static func find<Thing>(_ words: String, in things: [Thing], name: (Thing) -> String) -> [Thing] {
        let wanted = plain(words.trimmingCharacters(in: .whitespaces))
        guard !wanted.isEmpty else { return things }
        return things.enumerated().compactMap { place, thing -> (Thing, Int, Int)? in
            let name = plain(name(thing))
            guard let found = name.range(of: wanted) else { return nil }
            let isWordStart = found.lowerBound == name.startIndex || !name[name.index(before: found.lowerBound)].isLetter
            return (thing, found.lowerBound == name.startIndex ? 0 : isWordStart ? 1 : 2, place)
        }
        .sorted { ($0.1, $0.2) < ($1.1, $1.2) }.map(\.0)
    }

    private static func plain(_ text: String) -> String {
        text.replacing("đ", with: "d").replacing("Đ", with: "D").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }
}
