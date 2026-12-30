import AppKit
import SwiftUI

/// The window behind the panes: a soft ground with three lights on it. Drawn once as a small
/// picture and stretched: as gradients the size of the window it took tens of megabytes.
public struct Backdrop: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        Image(decorative: Self.picture(theme, isDark: scheme == .dark), scale: 1)
            .resizable()
            .interpolation(.high)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    @MainActor private static var last: (theme: Theme, isDark: Bool, picture: CGImage)?

    @MainActor private static func picture(_ theme: Theme, isDark: Bool) -> CGImage {
        if let last, last.theme == theme, last.isDark == isDark { return last.picture }
        let picture = paint(theme, isDark: isDark)
        last = (theme, isDark, picture)
        return picture
    }

    private static func paint(_ theme: Theme, isDark: Bool) -> CGImage {
        func color(_ role: Theme.Role) -> NSColor { theme.shade(role, isDark: isDark).color }
        return SoftLight.picture(ground: color(.ground), lights: [
            (color(.lightOne), CGPoint(x: 0, y: 0), 0.8), (color(.lightTwo), CGPoint(x: 1, y: 0), 0.65), (color(.lightThree), CGPoint(x: 0.5, y: 1), 0.6)
        ])
    }
}

/// Lights on a ground as one small picture, to be stretched over a window.
public enum SoftLight {
    /// Where each light stands and how far it reaches are shares of the window. Mixed as fractions,
    /// with a grain finer than one step of colour: eight bits alone show as patches on a dark ground.
    public static func picture(ground: NSColor, lights: [(color: NSColor, place: CGPoint, reach: CGFloat)]) -> CGImage {
        let (wide, high) = (480, 300)
        func parts(_ color: NSColor) -> SIMD4<Float> { SIMD4(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), Float(color.alphaComponent)) }
        let ground = parts(ground), lights = lights.map { (parts($0.color), SIMD2(Float($0.place.x), Float($0.place.y)), Float($0.reach)) }
        var pixels = [UInt8](repeating: 255, count: wide * high * 4)
        var seed: UInt32 = 2_463_534_242
        func grain() -> Float {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return Float(seed) / Float(UInt32.max)
        }
        let shape = Float(high) / Float(wide)
        for y in 0..<high {
            for x in 0..<wide {
                let place = SIMD2(Float(x) / Float(wide), Float(y) / Float(high))
                var color = ground
                for (light, center, reach) in lights {
                    let way = (place - center) * SIMD2(1, shape)
                    let near = max(0, 1 - (way.x * way.x + way.y * way.y).squareRoot() / reach)
                    // Fades out softly, without an edge.
                    color += (light - color) * (near * near * (3 - 2 * near) * light.w)
                }
                for part in 0..<3 { pixels[(y * wide + x) * 4 + part] = UInt8(max(0, min(255, color[part] * 255 + grain()))) }
            }
        }
        let data = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

public extension View {
    /// A plate of glass on the window, told from it by its light and its shadow. It has an outline only
    /// for those who asked macOS for more contrast. Drawn without a blur, which would change nothing on something
    /// as soft as the backdrop and cost frames under a long list.
    /// `isGlass` makes it the system's glass, for a pane that nothing large scrolls in.
    func pane(corner: CGFloat = Corner.pane, isGlass: Bool = false) -> some View { modifier(Pane(corner: corner, isGlass: isGlass)) }
}

private struct Pane: ViewModifier {
    let corner: CGFloat
    let isGlass: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .clipShape(.rounded(corner))
            .background {
                if isGlass {
                    Color.clear.glassEffect(.regular, in: .rounded(corner))
                } else {
                    SlidingPlate(corner: corner, fill: reduceTransparency ? .solid : .card, line: .edge, lineWidth: contrast == .increased ? 1 : 0, shadow: (0.12, 14, 5))
                }
            }
    }
}

/// Below a header, once something has gone under it.
public struct HeaderLine: View {
    private let isShown: Bool
    @Environment(\.theme) private var theme

    public init(isShown: Bool = true) { self.isShown = isShown }
    public var body: some View { theme.color(.line).frame(height: 1).opacity(isShown ? 0.6 : 0).animation(Movement.quick, value: isShown).accessibilityHidden(true) }
}

public extension Shape where Self == RoundedRectangle {
    static func rounded(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}
