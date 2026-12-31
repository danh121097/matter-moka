import SwiftUI

public extension View {
    /// The hand of the pointer stands over whatever can be clicked, and nowhere else.
    func clickable() -> some View { modifier(Clickable()) }

    /// Keep the light on its button while the menu it opened is in use.
    func hoverPlate(corner: CGFloat = Corner.row, color: Theme.Role = .hover, isOpen: Bool = false) -> some View {
        modifier(HoverPlate(corner: corner, color: color, isOpen: isOpen))
    }
}

private struct HoverPlate: ViewModifier {
    let corner: CGFloat
    let color: Theme.Role
    let isOpen: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let lit = isEnabled && (isHovered || isOpen)
        content
            .background {
                RoundedRectangle.rounded(corner).fill(theme.color(color))
                    .opacity(lit ? 1 : 0)
                    .moves(Movement.quick, value: lit)
            }
            .onHover { isHovered = $0 }
    }
}

private struct Clickable: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.pointerStyle(isEnabled ? .link : nil) }
}

/// A button that looks like nothing but its label. Every one of the app's own has this or a look of
/// `DesignSystem`, never `.plain`, which leaves the pointer as it is.
public struct BareButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.75 : 1).clickable()
    }
}

public extension ButtonStyle where Self == BareButtonStyle {
    static var bare: BareButtonStyle { BareButtonStyle() }
}

/// The one thing a screen is for.
public struct MainButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    private let isWide: Bool
    private let isLarge: Bool
    private let isRed: Bool

    /// `isWide` fills the width it is given, and `isRed` says that something is lost.
    public init(isWide: Bool = false, isLarge: Bool = false, isRed: Bool = false) { (self.isWide, self.isLarge, self.isRed) = (isWide, isLarge, isRed) }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isRed ? .white : theme.color(.onFill))
            .modifier(ButtonShape(isWide: isWide, isLarge: isLarge, isPressed: configuration.isPressed, fill: isRed ? AnyShapeStyle(Color(red: 0.8, green: 0.16, blue: 0.22)) : AnyShapeStyle(theme.fill)))
    }
}

/// Whatever else can be done. Beside a main one it is exactly as high.
public struct QuietButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    private let isWide: Bool

    public init(isWide: Bool = false) { self.isWide = isWide }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(theme.color(.text))
            .modifier(ButtonShape(isWide: isWide, isLarge: false, isPressed: configuration.isPressed, fill: nil))
    }
}

/// The size, the glass and the answer to a click of every button with words.
private struct ButtonShape: ViewModifier {
    let isWide: Bool
    let isLarge: Bool
    let isPressed: Bool
    let fill: AnyShapeStyle?
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .font(TypeScale.bodyStrong).lineLimit(1)
            .padding(.horizontal, isLarge ? 20 : 16)
            .frame(maxWidth: isWide ? .infinity : nil)
            .frame(height: isLarge ? Size.largeButton : Size.button)
            // Under the glass, which loses its tint when another app is in front.
            .background { if let fill { Capsule().fill(fill) } }
            .glassEffect((fill == nil ? Glass.regular : .clear).interactive(isEnabled), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .modifier(LitByPointer())
            .scaleEffect(isPressed ? 0.97 : 1)
            .moves(Movement.press, value: isPressed)
    }
}

/// Buttons answer the pointer with light too.
private struct LitByPointer: ViewModifier {
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.clickable().brightness(isHovered && isEnabled ? 0.07 : 0).onHover { isHovered = $0 }.animation(Movement.quick, value: isHovered)
    }
}

/// A round button that is only a sign. `label` says what it does, to people who hear or hover.
public struct SignButton: View {
    private let symbol: String
    private let label: String
    private let size: CGFloat
    private let isFilled: Bool
    private let action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false

    /// Apple draws a smile filled on a dark ground, and calls the open one its inverse.
    public nonisolated static func outlined(_ symbol: String, isDark: Bool) -> String { isDark && symbol == "face.smiling" ? "face.smiling.inverse" : symbol }

    public init(_ symbol: String, label: String, size: CGFloat = Size.signButton, isFilled: Bool = false, action: @escaping () -> Void) {
        (self.symbol, self.label, self.size, self.isFilled, self.action) = (symbol, label, size, isFilled, action)
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: Self.outlined(symbol, isDark: scheme == .dark))
                .font(.system(size: size * 0.44, weight: isFilled ? .bold : .medium))
                .foregroundStyle(theme.color(isFilled ? .onFill : .secondary))
                .frame(width: size, height: size)
                .background {
                    if isFilled { Circle().fill(theme.fill).glassEffect(.clear.interactive(), in: Circle()) } else { Circle().fill(theme.color(.hover)).opacity(isHovered ? 1 : 0) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// How many wait for the person.
public struct CountBadge: View {
    private let count: UInt32
    @Environment(\.theme) private var theme

    public init(_ count: UInt32) { self.count = count }

    public var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(TypeScale.count)
            .foregroundStyle(theme.color(.onFill))
            .padding(.horizontal, 5.5)
            .frame(minWidth: 18, minHeight: 18)
            .background(theme.fill, in: Capsule())
            .accessibilityLabel("\(count) for you")
    }
}

/// A box to type in, with the name of what belongs there above it and a sign for it inside.
public struct LabelledField<Field: View>: View {
    private let label: String
    private let symbol: String
    private let isFocused: Bool
    private let field: Field
    @Environment(\.theme) private var theme

    public init(_ label: String, symbol: String, isFocused: Bool, @ViewBuilder field: () -> Field) {
        (self.label, self.symbol, self.isFocused, self.field) = (label, symbol, isFocused, field())
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(TypeScale.label).foregroundStyle(theme.color(.secondary)).accessibilityHidden(true)
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.color(isFocused ? .mark : .tertiary)).frame(width: 18)
                    .accessibilityHidden(true)
                field.textFieldStyle(.plain).font(.system(size: 14.5)).accessibilityLabel(label)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(theme.color(.raised), in: .rounded(14))
            .background { RoundedRectangle.rounded(17).fill(theme.color(.wash)).padding(-3).opacity(isFocused ? 1 : 0) }
            .overlay { RoundedRectangle.rounded(14).strokeBorder(theme.color(isFocused ? .mark : .line), lineWidth: isFocused ? 1.5 : 1) }
            .animation(Movement.quick, value: isFocused)
        }
    }
}
