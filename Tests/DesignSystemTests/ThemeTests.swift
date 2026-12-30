import AppKit
import Testing
@testable import DesignSystem

struct ThemeTests {
    @Test(arguments: Theme.all, [false, true]) func wordsCanBeRead(theme: Theme, isDark: Bool) {
        // The darkest and the brightest a pane gets, where a light of the window shines through.
        let ground = theme.shade(.ground, isDark: isDark).color
        let lit = theme.shade(.lightOne, isDark: isDark).color.over(ground)
        for base in [ground, lit] {
            let pane = theme.shade(.card, isDark: isDark).color.over(base)
            for role in [Theme.Role.text, .secondary, .tertiary, .mark, .red] {
                #expect(theme.shade(role, isDark: isDark).color.contrast(to: pane) >= 4.5, "\(theme.title) \(role) dark: \(isDark)")
            }
            let bubble = theme.shade(.bubble, isDark: isDark).color.over(pane)
            for role in [Theme.Role.text, .secondary, .tertiary, .mark] {
                #expect(theme.shade(role, isDark: isDark).color.contrast(to: bubble) >= 4.5, "\(theme.title) \(role) on a message, dark: \(isDark)")
            }
        }
        for end in [Theme.Role.fillStart, .fillEnd] {
            #expect(theme.shade(.onFill, isDark: isDark).color.contrast(to: theme.shade(end, isDark: isDark).color) >= 4.5, "\(theme.title) \(end)")
        }
    }

    /// Edges, plates and signs stand out from what they are on, and coloured words from their own ground.
    @Test(arguments: Theme.all, [false, true]) func partsCanBeToldApart(theme: Theme, isDark: Bool) {
        func shade(_ role: Theme.Role) -> NSColor { theme.shade(role, isDark: isDark).color }
        let ground = shade(.ground), lit = shade(.lightOne).over(ground)
        func check(_ what: String, _ one: NSColor, _ other: NSColor, _ least: CGFloat) {
            let contrast = one.contrast(to: other)
            #expect(contrast >= least, "\(theme.title) \(isDark ? "dark" : "light"): \(what) \((contrast * 100).rounded() / 100)")
        }
        for (side, base) in [("dark side", ground), ("lit side", lit)] {
            let pane = shade(.card).over(base), bubble = shade(.bubble).over(shade(.solid))
            check("line, \(side)", shade(.line).over(pane), pane, 1.25)
            check("pane, \(side)", pane, base, isDark ? 1.2 : 1.08)
            check("edge of a pane, for more contrast, \(side)", shade(.edge).over(pane), base, 1.3)
            check("open channel, \(side)", shade(.mine), pane, 1.12)
            check("chosen line, \(side)", shade(.selected).over(pane), pane, 1.2)
            for sign in [Theme.Role.online, .away, .busy] { check("\(sign), \(side)", shade(sign), pane, 3) }
            for (words, plate) in [(Theme.Role.red, Theme.Role.redGround), (.amber, .amberGround), (.green, .greenGround), (.mark, .wash), (.onFound, .found), (.secondary, .selected), (.text, .code)] {
                check("\(words) on \(plate), \(side)", shade(words), shade(plate).over(pane), 4.5)
            }
            for words in [Theme.Role.text, .tertiary, .mark] { check("\(words) on a bubble", shade(words), bubble, 4.5) }
            check("bubble with its line, \(side)", shade(.line).over(bubble), pane, 1.15)
        }
for words in [Theme.Role.text, .secondary, .tertiary, .mark] { check("\(words) on one's own bubble", shade(words), shade(.mine), 4.5) }
    }

    @Test(arguments: [0x000000, 0xFFFFFF, 0xFFFF00, 0x0000FF, 0x808080, 0x00FF00] as [UInt32], [false, true]) func anyMixOfColoursCanBeRead(colour: UInt32, isDark: Bool) {
        for ground in [0x000000, 0xFFFFFF, 0xFF0000] as [UInt32] {
            wordsCanBeRead(theme: .saved(ThemeRecipe(accent: colour, glow: 0xFFFFFF, ground: ground).id), isDark: isDark)
        }
    }

    @Test func aThemeCanBeGivenToSomebodyElse() throws {
        let recipe = ThemeRecipe(accent: 0x7A5CFF, glow: 0x2FD8FF, ground: 0x00000F)
        #expect(recipe.id == "own:7A5CFF-2FD8FF-00000F")
        #expect(ThemeRecipe(id: " \(recipe.id.lowercased())\n") == recipe)
        for wrong in ["own:7A5CFF-2FD8FF", "blue", "own:7A5CFF-2FD8FF-00000G", "own:1-2-3"] { #expect(ThemeRecipe(id: wrong) == nil) }
        #expect(Set(Theme.all.map(\.id)).count == Theme.all.count)
    }

    @Test func initialsComeFromTheFirstTwoWords() {
        #expect(FaceColors.initials(of: "Linh Tran") == "LT")
        #expect(FaceColors.initials(of: "minh.anh") == "MA")
        #expect(FaceColors.initials(of: "Đức") == "Đ")
    }
}

private extension NSColor {
    func over(_ ground: NSColor) -> NSColor {
        func mix(_ part: KeyPath<NSColor, CGFloat>) -> CGFloat { self[keyPath: part] * alphaComponent + ground[keyPath: part] * (1 - alphaComponent) }
        return NSColor(srgbRed: mix(\.redComponent), green: mix(\.greenComponent), blue: mix(\.blueComponent), alpha: 1)
    }

    func contrast(to other: NSColor) -> CGFloat {
        let (one, two) = (luminance, other.luminance)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    private var luminance: CGFloat {
        func part(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(redComponent) + 0.7152 * part(greenComponent) + 0.0722 * part(blueComponent)
    }
}
