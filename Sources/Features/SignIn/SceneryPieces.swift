import SwiftUI

/// Pieces of a chat, flat and without words: what goes round behind the form.
enum SceneryPiece {
    case message, reply, typing, reactions, file, code, sound, channel, mention, photo, bell, lock, sent

    /// Drawn without the graphics chip: starting that for a few small pictures takes over a hundred
    /// megabytes for a moment.
    @MainActor var picture: CGImage? {
        var picture: CGImage?
        ImageRenderer(content: view.padding(3)).render { size, draw in
            guard let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            context.scaleBy(x: 2, y: 2)
            draw(context)
            picture = context.makeImage()
        }
        return picture
    }

    @MainActor @ViewBuilder private var view: some View {
        switch self {
        case .message:
            Card(width: 176) {
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Hue.sky.gradient).frame(width: 30, height: 30).overlay { Image(systemName: "person.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.9)) }
                    VStack(alignment: .leading, spacing: 7) { Bar(54, .white.opacity(0.75)); Bar(104); Bar(76) }.padding(.top, 3)
                }
            }
        case .reply:
            VStack(alignment: .leading, spacing: 8) { Bar(96, .white.opacity(0.85)); Bar(62, .white.opacity(0.55)) }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(LinearGradient(colors: [Hue.blue, Hue.violet], startPoint: .topLeading, endPoint: .bottomTrailing), in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18, style: .continuous))
        case .typing:
            HStack(spacing: 6) { ForEach([0.95, 0.65, 0.4], id: \.self) { Circle().fill(.white.opacity($0)).frame(width: 9, height: 9) } }
                .padding(.horizontal, 16).frame(height: 36).background(Hue.raised, in: Capsule()).overlay { Capsule().strokeBorder(Hue.edge) }
        case .reactions:
            HStack(spacing: 7) { Reaction("👍", "8", Hue.sky); Reaction("🎉", "3", Hue.violet); Reaction("❤️", "5", Hue.rose) }
        case .file:
            Card(width: 158) {
                HStack(spacing: 11) {
                    Sign("doc.text.fill", Hue.rose, 34)
                    VStack(alignment: .leading, spacing: 7) { Bar(74, .white.opacity(0.75)); Bar(42) }
                }
            }
        case .code:
            Card(width: 164) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) { Bar(28, Hue.violet); Bar(46, Hue.sky) }
                    HStack(spacing: 5) { Bar(36, Hue.mint); Bar(24); Bar(30, Hue.gold) }.padding(.leading, 14)
                    HStack(spacing: 5) { Bar(22, Hue.rose); Bar(50) }.padding(.leading, 14)
                    Bar(18, Hue.violet)
                }
            }
        case .sound:
            HStack(spacing: 10) {
                Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(Hue.night).frame(width: 30, height: 30).background(Hue.mint, in: Circle())
                HStack(spacing: 3) { ForEach(Array([8, 15, 22, 12, 26, 18, 9, 20, 13, 24, 16, 8].enumerated()), id: \.offset) { Capsule().fill(Hue.mint.opacity($0.offset < 6 ? 1 : 0.4)).frame(width: 3, height: CGFloat($0.element)) } }
            }
            .padding(.leading, 7).padding(.trailing, 16).frame(height: 44).background(Hue.raised, in: Capsule()).overlay { Capsule().strokeBorder(Hue.edge) }
        case .channel: Tag("#", 58, Hue.sky)
        case .mention: Tag("@", 44, Hue.gold)
        case .photo:
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Hue.violet, Hue.rose, Hue.gold], startPoint: .top, endPoint: .bottom)
                Circle().fill(.white.opacity(0.9)).frame(width: 20, height: 20).offset(x: 30, y: -46)
                Hills().fill(Hue.night.opacity(0.45)).frame(height: 48)
                Hills().fill(Hue.night.opacity(0.75)).frame(height: 34).scaleEffect(x: -1)
            }
            .frame(width: 124, height: 88).clipShape(.rect(cornerRadius: 15, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(.white.opacity(0.3)) }
        case .bell:
            Sign("bell.fill", Hue.gold, 50).overlay(alignment: .topTrailing) {
                Text("2").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 19, height: 19).background(Color(red: 1, green: 0.27, blue: 0.36), in: Circle()).offset(x: 5, y: -5)
            }
            .padding(5)
        case .lock: Sign("lock.fill", Hue.mint, 46)
        case .sent: Sign("paperplane.fill", Hue.blue, 50)
        }
    }
}

private enum Hue {
    static let sky = Color(red: 0.31, green: 0.8, blue: 1), blue = Color(red: 0.25, green: 0.5, blue: 1), violet = Color(red: 0.56, green: 0.45, blue: 1)
    static let rose = Color(red: 1, green: 0.44, blue: 0.64), gold = Color(red: 1, green: 0.75, blue: 0.35), mint = Color(red: 0.3, green: 0.88, blue: 0.7)
    static let night = Color(red: 0.03, green: 0.05, blue: 0.13), raised = Color(red: 0.085, green: 0.12, blue: 0.24), edge = Color(red: 0.55, green: 0.7, blue: 1).opacity(0.28)
}

/// A line of writing that says nothing.
private struct Bar: View {
    private let width: CGFloat, color: Color
    init(_ width: CGFloat, _ color: Color = .white.opacity(0.3)) { (self.width, self.color) = (width, color) }
    var body: some View { Capsule().fill(color).frame(width: width, height: 7) }
}

private struct Card<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(13).frame(width: width, alignment: .leading).background(Hue.raised, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Hue.edge) }
    }
}

private struct Sign: View {
    private let symbol: String, color: Color, size: CGFloat
    init(_ symbol: String, _ color: Color, _ size: CGFloat) { (self.symbol, self.color, self.size) = (symbol, color, size) }
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(color).frame(width: size, height: size)
            .background(color.opacity(0.18), in: .rect(cornerRadius: size * 0.3, style: .continuous)).background(Hue.raised, in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(color.opacity(0.45)) }
    }
}

private struct Tag: View {
    private let sign: String, width: CGFloat, color: Color
    init(_ sign: String, _ width: CGFloat, _ color: Color) { (self.sign, self.width, self.color) = (sign, width, color) }
    var body: some View {
        HStack(spacing: 7) { Text(sign).font(.system(size: 17, weight: .bold)).foregroundStyle(color); Bar(width, color.opacity(0.6)) }
            .padding(.horizontal, 14).frame(height: 36).background(color.opacity(0.16), in: Capsule()).background(Hue.raised, in: Capsule()).overlay { Capsule().strokeBorder(color.opacity(0.45)) }
    }
}

private struct Reaction: View {
    private let emoji: String, count: String, color: Color
    init(_ emoji: String, _ count: String, _ color: Color) { (self.emoji, self.count, self.color) = (emoji, count, color) }
    var body: some View {
        HStack(spacing: 5) { Text(emoji).font(.system(size: 15)); Text(count).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white) }
            .padding(.horizontal, 10).frame(height: 32).background(color.opacity(0.2), in: Capsule()).background(Hue.raised, in: Capsule()).overlay { Capsule().strokeBorder(color.opacity(0.5)) }
    }
}

private struct Hills: Shape {
    func path(in box: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: box.minX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.midY))
            path.addQuadCurve(to: CGPoint(x: box.width * 0.55, y: box.midY), control: CGPoint(x: box.width * 0.28, y: box.minY - box.height * 0.5))
            path.addQuadCurve(to: CGPoint(x: box.maxX, y: box.height * 0.6), control: CGPoint(x: box.width * 0.8, y: box.maxY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        }
    }
}
