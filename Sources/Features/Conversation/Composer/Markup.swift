import AppKit

/// Changes to the Markdown being written, as a new text and what is selected in it. Ranges count as
/// AppKit does.
struct Markup: Equatable {
    var text: String
    var selection: NSRange

    enum Mark: CaseIterable, Hashable {
        case bold, italic, strike, code, link, bullets, numbers, quote, codeBlock, rule
        case heading(Int), plain

        static let allCases: [Mark] = [.bold, .italic, .strike, .code, .link, .bullets, .numbers, .quote, .codeBlock, .rule]
    }

    func applying(_ mark: Mark) -> Markup {
        switch mark {
        case .bold: wrapped("**", "**")
        case .italic: wrapped("_", "_")
        case .strike: wrapped("~~", "~~")
        case .code: wrapped("`", "`")
        case .link: linked()
        case .bullets: lines { _, line in "- " + line } without: { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : nil }
        case .numbers: lines { "\($0 + 1). " + $1 } without: { line in line.firstMatch(of: #/^\d+\. /#).map { String(line[$0.range.upperBound...]) } }
        case .quote: lines { _, line in "> " + line } without: { $0.hasPrefix("> ") ? String($0.dropFirst(2)) : nil }
        case .heading(let level): lines { _, line in String(repeating: "#", count: level) + " " + Self.bare(line) } without: { _ in nil }
        case .plain: lines { _, line in Self.bare(line) } without: { _ in nil }
        case .codeBlock: wrapped("```\n", "\n```")
        case .rule: inserting("\n---\n")
        }
    }

    /// Puts something in place of the selection.
    func inserting(_ new: String) -> Markup {
        Markup(text: (text as NSString).replacingCharacters(in: selection, with: new), selection: NSRange(location: selection.location + (new as NSString).length, length: 0))
    }

    /// The same mark again takes it away.
    private func wrapped(_ start: String, _ end: String) -> Markup {
        let whole = text as NSString, (before, after) = ((start as NSString).length, (end as NSString).length)
        let outer = NSRange(location: selection.location - before, length: selection.length + before + after)
        if outer.location >= 0, NSMaxRange(outer) <= whole.length, whole.substring(with: NSRange(location: outer.location, length: before)) == start,
           whole.substring(with: NSRange(location: NSMaxRange(selection), length: after)) == end {
            return Markup(text: whole.replacingCharacters(in: outer, with: whole.substring(with: selection)), selection: NSRange(location: outer.location, length: selection.length))
        }
        return Markup(text: whole.replacingCharacters(in: selection, with: start + whole.substring(with: selection) + end),
                      selection: NSRange(location: selection.location + before, length: selection.length))
    }

    /// The address is what is still missing, so it is selected.
    private func linked() -> Markup {
        let whole = text as NSString, words = whole.substring(with: selection)
        let isAddress = words.hasPrefix("http://") || words.hasPrefix("https://")
        let (label, address) = isAddress ? ("text", words) : (words.isEmpty ? "text" : words, "https://")
        let new = whole.replacingCharacters(in: selection, with: "[\(label)](\(address))")
        let place = isAddress ? NSRange(location: selection.location + 1, length: 4) : NSRange(location: selection.location + (label as NSString).length + 3, length: 8)
        return Markup(text: new, selection: place)
    }

    private func lines(_ make: (Int, String) -> String, without: (String) -> String?) -> Markup {
        let whole = text as NSString
        var range = whole.lineRange(for: selection)
        // The line break at the end is not part of the last line.
        if range.length > 0, whole.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
        let old = whole.substring(with: range).components(separatedBy: "\n")
        let bare = old.map(without)
        let new = (bare.allSatisfy { $0 != nil } ? bare.compactMap(\.self) : old.enumerated().map { make($0.offset, $0.element) }).joined(separator: "\n")
        let length = (new as NSString).length
        return Markup(text: whole.replacingCharacters(in: range, with: new),
                      selection: selection.length == 0 ? NSRange(location: range.location + length, length: 0) : NSRange(location: range.location, length: length))
    }

    private static func bare(_ line: String) -> String { line.replacing(#/^#{1,6} /#, with: "") }
}

extension Markup.Mark {
    init?(key: String, modifiers: NSEvent.ModifierFlags) {
        switch (key.lowercased(), modifiers.intersection([.command, .shift, .option, .control])) {
        case ("b", .command): self = .bold
        case ("i", .command): self = .italic
        case ("x", [.command, .shift]): self = .strike
        case ("u", [.command, .shift]): self = .link
        case ("c", [.command, .shift]): self = .code
        default: return nil
        }
    }
}
