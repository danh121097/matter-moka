import ChatCore
import Foundation

/// Finds the words of a search in a message, as the server finds them: whole ones, large or small.
enum WordMarks {
    /// Words with a mark of their own, such as `from:linh`, say where to look and stand in no message.
    static func words(of search: String) -> [String] {
        search.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”")) }
            .filter { !$0.isEmpty && !$0.contains(":") && !$0.hasPrefix("-") }
    }

    static func ranges(of words: [String], in text: String) -> [NSRange] {
        let whole = text as NSString
        return words.flatMap { word -> [NSRange] in
            // `coin*` stands for everything that starts so.
            let isStart = word.hasSuffix("*"), word = isStart ? String(word.dropLast()) : word
            guard !word.isEmpty else { return [] }
            var found: [NSRange] = [], from = 0
            while from < whole.length {
                let range = whole.range(of: word, options: .caseInsensitive, range: NSRange(location: from, length: whole.length - from))
                guard range.location != NSNotFound else { break }
                var end = range.location + range.length
                if isStart { while isLetter(whole, end) { end += 1 } }
                if !isLetter(whole, range.location - 1), !isLetter(whole, end) { found.append(NSRange(location: range.location, length: end - range.location)) }
                from = max(end, from + 1)
            }
            return found
        }
    }

    /// In the name of a file any part counts.
    static func parts(of words: [String], in name: String) -> [NSRange] {
        words.map { (name.withPlainD as NSString).range(of: $0.withPlainD, options: [.caseInsensitive, .diacriticInsensitive]) }.filter { $0.location != NSNotFound }
    }

    private static func isLetter(_ text: NSString, _ index: Int) -> Bool {
        guard index >= 0, index < text.length, let letter = Unicode.Scalar(text.character(at: index)) else { return false }
        return CharacterSet.alphanumerics.contains(letter)
    }
}
