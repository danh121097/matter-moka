import AppKit

/// The first lines of a file of words, drawn as a sheet of paper that can be read in a message.
enum FirstLines {
    static let size = CGSize(width: 320, height: 200)
    private static let line: CGFloat = 16
    private static let edge: CGFloat = 12

    static func read(_ file: URL) -> [String]? {
        // What fits is far less than this, however large the file is.
        guard let handle = try? FileHandle(forReadingFrom: file), let data = try? handle.read(upToCount: 8192), !data.contains(0) else { return nil }
        // The end may be in the middle of a letter, which is then shown as a mark nobody sees.
        let words = String(decoding: data, as: UTF8.self)
        return words.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(Int(size.height / line)).map {
            String($0.replacing("\t", with: "    ").prefix(120))
        }
    }

    static func picture(of file: URL) -> CGImage? {
        guard let lines = read(file), let context = CGContext(
            data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(CGColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), numbers = String(lines.count).count
        func draw(_ words: String, x: CGFloat, y: CGFloat, _ color: CGColor) {
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])), context)
        }
        let start = edge + CGFloat(numbers) * font.maximumAdvancement.width + 10
        for (index, words) in lines.enumerated() {
            let y = size.height - edge - font.ascender - CGFloat(index) * line
            guard y > 4 else { break }
            draw(String(repeating: " ", count: numbers - String(index + 1).count) + "\(index + 1)", x: edge, y: y, CGColor(srgbRed: 0.55, green: 0.57, blue: 0.64, alpha: 1))
            draw(words, x: start, y: y, CGColor(srgbRed: 0.11, green: 0.13, blue: 0.2, alpha: 1))
        }
        return context.makeImage()
    }
}
