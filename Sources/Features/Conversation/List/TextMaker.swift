import AppKit
import ChatCore
import DesignSystem

/// Turns the spans of the core into text with fonts and colours.
struct TextMaker: Sendable {
    let ink: Ink
    var marks: [String] = []

    static let size: CGFloat = 14
    static let lineHeight: CGFloat = 20

    func color(_ role: Theme.Role) -> CGColor { ink[role] }

    func plain(_ text: String, size: CGFloat = Self.size, weight: NSFont.Weight = .regular, _ role: Theme.Role = .text) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: Letters.font(size: size, weight: weight), Self.foreground: color(role)])
    }

    func fileName(_ name: String, size: CGFloat, weight: NSFont.Weight, _ role: Theme.Role = .text) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: plain(name, size: size, weight: weight, role))
        return marked(text, WordMarks.parts(of: marks, in: name))
    }

    func code(_ text: String) -> NSAttributedString {
        marked(NSMutableAttributedString(string: text, attributes: [.font: Letters.font(size: 12.5, isCode: true), Self.foreground: color(.text)]))
    }

    /// `growsEmoji` shows a few emoji large when there is nothing else, as a message of them is.
    func text(_ spans: [Span], size: CGFloat = Self.size, weight: NSFont.Weight = .regular, _ role: Theme.Role = .text, growsEmoji: Bool = false) -> NSAttributedString {
        let size = growsEmoji && Self.isOnlyEmoji(spans) ? 34 : size
        let whole = NSMutableAttributedString()
        for span in spans {
            var look: [NSAttributedString.Key: Any] = [:]
            let font = Letters.font(size: span.code ? size - 1.5 : size, weight: span.code ? weight : span.bold ? .bold : span.mention ? .semibold : weight, isCode: span.code, isItalic: span.italic)
            look[.font] = font
            look[Self.foreground] = color(span.link != nil || span.mention ? .mark : role)
            if span.strike { look[TextBox.strike] = color(role) }
            if let link = span.link {
                look[TextBox.link] = link
            }
            if span.isMe || span.mention {
                look[TextBox.ground] = ink[span.isMe ? .amberGround : .wash]
                if span.isMe { look[Self.foreground] = ink[.amber] }
            } else if span.code {
                look[TextBox.ground] = ink[.selected]
            }
            if let emoji = span.emoji {
                // An empty place as large as a letter; the picture is drawn into it.
                look[TextBox.emoji] = emoji
                look[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = Self.emojiPlace(size: size * 1.45)
                whole.append(NSAttributedString(string: "\u{FFFC}", attributes: look))
            } else {
                whole.append(span.code ? NSAttributedString(string: span.text, attributes: look) : Self.withLargerEmoji(span.text, look, font))
            }
        }
        return marked(whole)
    }

    /// The words of a search on a ground that stands out from everything else in a message.
    private func marked(_ text: NSMutableAttributedString, _ ranges: [NSRange]? = nil) -> NSAttributedString {
        guard ranges != nil || !marks.isEmpty else { return text }
        for range in ranges ?? WordMarks.ranges(of: marks, in: text.string) { text.addAttributes([TextBox.ground: ink[.found], Self.foreground: ink[.onFound]], range: range) }
        return text
    }

    /// Emoji look smaller than letters of the same size, so between words they get a little more.
    private static func withLargerEmoji(_ text: String, _ look: [NSAttributedString.Key: Any], _ font: NSFont) -> NSAttributedString {
        guard text.unicodeScalars.contains(where: { $0.value > 0x2000 && ($0.properties.isEmojiPresentation || $0.value == 0xFE0F) }) else { return NSAttributedString(string: text, attributes: look) }
        let made = NSMutableAttributedString(string: text, attributes: look)
        let larger = Letters.font(size: font.pointSize * (font.pointSize > 30 ? 1 : 1.18))
        var at = 0
        for letter in text {
            let length = letter.utf16.count
            if letter.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) { made.addAttribute(.font, value: larger, range: NSRange(location: at, length: length)) }
            at += length
        }
        return made
    }

    private static let foreground = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    /// Up to three emoji alone are shown large.
    static func isOnlyEmoji(_ spans: [Span]) -> Bool {
        var count = 0
        for span in spans {
            if span.emoji != nil { count += 1; continue }
            for letter in span.text where !letter.isWhitespace {
                guard letter.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) else { return false }
                count += 1
            }
        }
        return (1...3).contains(count)
    }

    private static func emojiPlace(size: CGFloat) -> CTRunDelegate? {
        let side = UnsafeMutablePointer<CGFloat>.allocate(capacity: 1)
        side.initialize(to: size)
        var calls = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1,
            dealloc: { $0.assumingMemoryBound(to: CGFloat.self).deallocate() },
            getAscent: { $0.assumingMemoryBound(to: CGFloat.self).pointee * 0.8 },
            getDescent: { $0.assumingMemoryBound(to: CGFloat.self).pointee * 0.2 },
            getWidth: { $0.assumingMemoryBound(to: CGFloat.self).pointee }
        )
        return CTRunDelegateCreate(&calls, side)
    }
}
