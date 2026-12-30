import AppKit
import SwiftUI

/// Every colour of the app. Nothing else names one, so that another theme can take its place.
public struct Theme: Equatable, Sendable, Identifiable {
    /// What a colour is for.
    public enum Role: Int, CaseIterable, Sendable {
        case text, secondary, tertiary
        /// The window behind everything, and the three lights on it.
        case ground, lightOne, lightTwo, lightThree
        /// A plate of glass, and one that nothing shines through.
        case card, solid, edge
        case raised, hover, selected, line, faint
        /// Signs and links, the ground behind them, and the two ends of a filled button.
        case mark, wash, fillStart, fillEnd, onFill
        case red, redGround, amber, amberGround, green, greenGround
        /// A word that was searched for.
        case found, onFound
        case online, away, busy
        /// One's own message, somebody else's, and a block of code.
        case mine, bubble, code
    }

    public struct Shade: Equatable, Sendable {
        let rgb: UInt32
        let alpha: CGFloat

        init(_ rgb: UInt32, _ alpha: CGFloat = 1) { (self.rgb, self.alpha) = (rgb, alpha) }

        public var color: NSColor {
            NSColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
        }
    }

    public let id: String
    public let title: String
    let light: [Role: Shade]
    let dark: [Role: Shade]

    public static func == (one: Theme, other: Theme) -> Bool { one.id == other.id }

    public func shade(_ role: Role, isDark: Bool) -> Shade { (isDark ? dark : light)[role] ?? Shade(0xFF00FF) }

    /// Follows the light or dark look of where it is drawn.
    public func color(_ role: Role) -> Color {
        let (day, night) = (shade(role, isDark: false).color, shade(role, isDark: true).color)
        return Color(nsColor: NSColor(name: nil) { $0.isDark ? night : day })
    }

    /// Behind white words and signs.
    public var fill: LinearGradient {
        LinearGradient(colors: [color(.fillStart), color(.fillEnd)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

public extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

public extension EnvironmentValues {
    @Entry var theme = Theme.blue
}

public extension Theme {
    /// One colour of light, in the shades that words and signs need.
    private init(_ id: String, _ title: String, main: UInt32, bright: UInt32, light: (mark: UInt32, UInt32, UInt32), dark: (mark: UInt32, UInt32, UInt32)) {
        self.id = id
        self.title = title
        let day = Tint(light.mark).standingOut(on: Tint(0xFFFFFF).mixed(with: Tint(main), 0.12), towards: Tint(0)).paleMessage
        self.light = Self.day.merging([
            .lightOne: Shade(main, 0.13), .lightTwo: Shade(bright, 0.17), .lightThree: Shade(bright, 0.13),
            .mark: day.mark.shade(), .mine: day.ground.shade(), .bubble: Shade(main, 0.07), .wash: Shade(main, 0.10), .fillStart: Shade(light.1), .fillEnd: Shade(light.2)
        ]) { $1 }
        // The brightest place words of the theme stand on: a message on the lit side of a pane.
        var glow = 0.26
        func message(_ tint: Tint) -> Tint { Tint(0x0B111F).mixed(with: Tint(main), glow).mixed(with: Tint(0xFFFFFF), Theme.nightCard).mixed(with: tint, 0.13) }
        // A bright colour shines less, or it would swallow the quiet words.
        while Tint(0xC6C9D7).contrast(to: message(Tint(dark.mark))) < 4.6, glow > 0.1 { glow -= 0.01 }
        let night = Tint(dark.mark).moved(to: Tint(0xFFFFFF), until: { $0.contrast(to: message($0)) >= 4.6 }).shade()
        self.dark = Self.night.merging([
            .lightOne: Shade(main, glow), .lightTwo: Shade(bright, 0.10), .lightThree: Shade(main, glow * 0.6),
            .mark: night, .mine: Tint(main).deepMessage(mark: Tint(night.rgb)).shade(), .bubble: Shade(night.rgb, 0.13), .wash: Shade(night.rgb, 0.12), .fillStart: Shade(dark.1), .fillEnd: Shade(dark.2)
        ]) { $1 }
    }

    static let blue = Theme("blue", "Blue", main: 0x0065F8, bright: 0x00CAFF, light: (0x0059DE, 0x0A6CFF, 0x0058E6), dark: (0x62BAFF, 0x0A6CFF, 0x0064F5))

    static let all: [Theme] = [
        blue,
        Theme("indigo", "Indigo", main: 0x5B5BF6, bright: 0x9A9CFF, light: (0x4A45E0, 0x5E5CF0, 0x4540D8), dark: (0xA7A9FF, 0x6461F2, 0x5E59F1)),
        Theme("purple", "Purple", main: 0x9333FF, bright: 0xD08CFF, light: (0x7E22E0, 0x9333F5, 0x7A1FE0), dark: (0xD3A0FF, 0x9A3DFF, 0x9237F8)),
        Theme("pink", "Pink", main: 0xFF2E7E, bright: 0xFF8FC0, light: (0xCC1464, 0xE0206F, 0xC81463), dark: (0xFF94BE, 0xDE1F6E, 0xD41B69)),
        Theme("orange", "Orange", main: 0xFF6A1F, bright: 0xFFB86B, light: (0xC2410C, 0xD0470D, 0xCE3711), dark: (0xFFB070, 0xD0470D, 0xCE3711)),
        Theme("green", "Green", main: 0x17C77B, bright: 0x86F2BE, light: (0x08794A, 0x0B8849, 0x067F4F), dark: (0x6FF0B2, 0x0B8849, 0x067F4F)),
        Theme("teal", "Teal", main: 0x06B6C9, bright: 0x7CEBF2, light: (0x0A7383, 0x078290, 0x087A96), dark: (0x6BEAF2, 0x078290, 0x087A96)),
        Theme("mocha", "Mocha", main: 0xA8713F, bright: 0xE3BD98, light: (0x87562B, 0x8F5C2F, 0x7D4F26), dark: (0xDDB38A, 0x9C693A, 0x946336))
    ] + ([
        ("midnight", "Midnight", 0x3D7BFF, 0x8A5CFF, 0x000000), ("graphite", "Graphite", 0x8E97A8, 0xC3CAD6, 0x17181B),
        ("aurora", "Aurora", 0x2FD8B0, 0x7A5CFF, 0x0C1826), ("sunset", "Sunset", 0xFF5F6D, 0xFFC371, 0x23131F),
        ("cherry", "Cherry", 0xE5264F, 0xFF8FA3, 0x1C0D14), ("lavender", "Lavender", 0xA78BFA, 0xF0ABFC, 0x1B1830),
        ("forest", "Forest", 0x3FA36B, 0xC9D77E, 0x0F1D17), ("ocean", "Ocean", 0x1E9BD7, 0x4FE3D0, 0x071E2C),
        ("gold", "Gold", 0xE0A526, 0xFFE08A, 0x1C1710), ("nord", "Nord", 0x88C0D0, 0x81A1C1, 0x2E3440),
        ("dracula", "Dracula", 0xBD93F9, 0xFF79C6, 0x282A36), ("tokyo", "Tokyo Night", 0x7AA2F7, 0xBB9AF7, 0x1A1B26),
        ("latte", "Catppuccin", 0xCBA6F7, 0xF5C2E7, 0x1E1E2E), ("rose", "Rosé Pine", 0xEB6F92, 0xC4A7E7, 0x191724),
        ("gruvbox", "Gruvbox", 0xFE8019, 0xFABD2F, 0x282828), ("solar", "Solarized", 0x268BD2, 0x2AA198, 0x002B36)
    ] as [(String, String, UInt32, UInt32, UInt32)]).map { ThemeRecipe(accent: $0.2, glow: $0.3, ground: $0.4).theme($0.0, $0.1) }

    /// One of ours, or one of the person's own, whose id is its recipe.
    static func saved(_ id: String, title: String = "Mine") -> Theme {
        all.first { $0.id == id } ?? ThemeRecipe(id: id)?.theme(id, title) ?? .blue
    }

    /// How much white is in a pane. It has no outline, so this alone tells it from the window.
    internal static let dayCard = 0.9, nightCard = 0.1
    internal static let day: [Role: Shade] = [
        .text: Shade(0x10142A), .secondary: Shade(0x494C5F), .tertiary: Shade(0x575A6C),
        .ground: Shade(0xEDF0FA), .card: Shade(0xFFFFFF, dayCard), .solid: Shade(0xFDFDFF), .edge: Shade(0x1A2A6C, 0.36),
        .raised: Shade(0x1A2A6C, 0.055), .hover: Shade(0x1A2A6C, 0.07), .selected: Shade(0x1A2A6C, 0.12), .line: Shade(0x1A2A6C, 0.15),
        .faint: Shade(0x8287A0), .onFill: Shade(0xFFFFFF),
        .red: Shade(0xB4232F), .redGround: Shade(0xE5484D, 0.13), .amber: Shade(0x7E4B05), .amberGround: Shade(0xF2A20C, 0.17), .found: Shade(0xFFD84D), .onFound: Shade(0x1A1405),
        .green: Shade(0x08634A), .greenGround: Shade(0x12A98A, 0.15),
        .online: Shade(0x0C8F73), .away: Shade(0xB27400), .busy: Shade(0xD8343C), .bubble: Shade(0xFFFFFF), .code: Shade(0xF1F3FA)
    ]
    internal static let night: [Role: Shade] = [
        .text: Shade(0xF5F6FF), .secondary: Shade(0xD6D9E5), .tertiary: Shade(0xC6C9D7),
        .ground: Shade(0x0B111F), .card: Shade(0xFFFFFF, nightCard), .solid: Shade(0x1C2030), .edge: Shade(0xFFFFFF, 0.18),
        .raised: Shade(0xFFFFFF, 0.07), .hover: Shade(0xFFFFFF, 0.08), .selected: Shade(0xFFFFFF, 0.14), .line: Shade(0xFFFFFF, 0.14),
        .faint: Shade(0x8B90A8), .onFill: Shade(0xFFFFFF),
        .red: Shade(0xFFB0AD), .redGround: Shade(0xFF6B6B, 0.14), .amber: Shade(0xFFD27A), .amberGround: Shade(0xFFB93D, 0.17), .found: Shade(0xFFD34E), .onFound: Shade(0x1A1405),
        .green: Shade(0x86F0CE), .greenGround: Shade(0x5DF8D8, 0.15),
        .online: Shade(0x2FD8B0), .away: Shade(0xE9A92B), .busy: Shade(0xFF6B70), .bubble: Shade(0x262B3D), .code: Shade(0x000000, 0.28)
    ]
}
