import AppKit
import DesignSystem

/// The colours of a theme for one look, light or dark, ready for Core Graphics on any thread.
struct Ink: Sendable, Equatable {
    let theme: Theme
    let isDark: Bool
    private let colors: [CGColor]

    init(_ theme: Theme, isDark: Bool) {
        (self.theme, self.isDark) = (theme, isDark)
        colors = Theme.Role.allCases.map { theme.shade($0, isDark: isDark).color.cgColor }
    }

    subscript(_ role: Theme.Role) -> CGColor { colors[role.rawValue] }

    static func == (one: Ink, other: Ink) -> Bool { one.theme == other.theme && one.isDark == other.isDark }
}
