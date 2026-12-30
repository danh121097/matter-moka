import AppKit

/// The fonts of messages, each made once and by one thread at a time. Rows are laid out on every
/// core, and asked from there macOS has handed back no font at all, although it says it never does.
/// Core Text ends the app over a text without one.
enum Letters {
    private struct Kind: Hashable {
        let size: CGFloat
        let weight: CGFloat
        let isCode: Bool
        let isItalic: Bool
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [Kind: NSFont] = [:]

    static func font(size: CGFloat, weight: NSFont.Weight = .regular, isCode: Bool = false, isItalic: Bool = false) -> NSFont {
        let kind = Kind(size: size, weight: weight.rawValue, isCode: isCode, isItalic: isItalic)
        return lock.withLock {
            if let font = made[kind] { return font }
            guard var font = real(isCode ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)) else {
                // Not kept, so that the next text gets the right one.
                return CTFontCreateWithName("Helvetica" as CFString, size, nil)
            }
            if isItalic { font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font }
            made[kind] = font
            return font
        }
    }

    /// `text`, with a font wherever it had none.
    static func complete(_ text: NSAttributedString) -> NSAttributedString {
        var isComplete = true
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { font, _, stop in
            if font == nil { (isComplete, stop.pointee) = (false, true) }
        }
        return isComplete ? text : NSAttributedString(string: text.string, attributes: [.font: font(size: TextMaker.size)])
    }

    /// Swift trusts the promise that there is a font; its address tells whether that is so.
    private static func real(_ font: NSFont) -> NSFont? { unsafeBitCast(font, to: Int.self) == 0 ? nil : font }
}
