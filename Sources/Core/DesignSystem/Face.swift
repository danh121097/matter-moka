import SwiftUI

/// Somebody's picture, or their initials on one of a few colours until it is here.
public struct Face: View {
    private let name: String
    private let id: String
    private let picture: CGImage?
    private let size: CGFloat
    private let sign: Sign?
    @Environment(\.theme) private var theme

    /// The dot that says whether somebody is here. A ring says they are not, so that it does not
    /// take the colour alone to tell.
    public struct Sign {
        let color: Color
        let isRing: Bool

        public init(_ color: Color, isRing: Bool = false) { (self.color, self.isRing) = (color, isRing) }
    }

    public init(id: String, name: String, picture: CGImage?, size: CGFloat, sign: Sign? = nil) {
        (self.id, self.name, self.picture, self.size, self.sign) = (id, name, picture, size, sign)
    }

    public var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 2).resizable().scaledToFill()
            } else {
                let (top, bottom) = FaceColors.of(id)
                Text(FaceColors.initials(of: name))
                    .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(LinearGradient(colors: [Color(nsColor: top), Color(nsColor: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            if let sign {
                SignDot(sign, size: dot)
                    .padding(1.5).background(theme.color(.solid), in: Circle())
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityHidden(true)
    }

    private var dot: CGFloat { max(7, size * 0.26) }
}

public struct SignDot: View {
    private let sign: Face.Sign
    private let size: CGFloat

    public init(_ sign: Face.Sign, size: CGFloat) { (self.sign, self.size) = (sign, size) }

    public var body: some View {
        Circle().strokeBorder(sign.color, lineWidth: sign.isRing ? max(1.5, size * 0.2) : size / 2).frame(width: size, height: size)
    }
}

/// The same for the lists that AppKit draws.
public enum FaceColors {
    /// The same person always has the same colour.
    public static func of(_ id: String) -> (NSColor, NSColor) {
        let number = id.unicodeScalars.reduce(UInt32(5381)) { $0 &* 33 &+ $1.value }
        return pairs[Int(number % UInt32(pairs.count))]
    }

    /// "Linh Tran" is LT, "studio" is S.
    public static func initials(of name: String) -> String {
        name.split { !$0.isLetter && !$0.isNumber }.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    private static let pairs: [(NSColor, NSColor)] = [
        (0x4C7CF0, 0x2A3FA8), (0xE0609C, 0xB8327A), (0x2FA38C, 0x0B6E62), (0xC68A3E, 0x8A5418),
        (0x8C6BF2, 0x5530B8), (0xE0705A, 0xA63A2A), (0x4AA3C8, 0x1E6388), (0x7D8A48, 0x525F2C)
    ].map { (Theme.Shade($0.0).color, Theme.Shade($0.1).color) }
}
