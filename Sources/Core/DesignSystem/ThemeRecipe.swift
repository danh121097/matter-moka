import AppKit

/// Three colours a whole theme is made from. Whatever they are, words stay readable: every shade is
/// moved until it stands out enough.
public struct ThemeRecipe: Equatable, Sendable {
    /// Buttons, own messages and signs.
    public var accent: UInt32
    /// The second light on the window, and the other end of a filled button.
    public var glow: UInt32
    /// What the window is of, taken darker or lighter as the look needs.
    public var ground: UInt32

    public init(accent: UInt32, glow: UInt32, ground: UInt32) { (self.accent, self.glow, self.ground) = (accent, glow, ground) }

    private static let prefix = "own:"

    /// The recipe as words, which is also what one gives to somebody else.
    public var id: String { Self.prefix + [accent, glow, ground].map { String(format: "%06X", $0) }.joined(separator: "-") }

    public init?(id: String) {
        let words = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.lowercased().hasPrefix(Self.prefix) else { return nil }
        let parts = words.dropFirst(Self.prefix.count).split(separator: "-")
        let colours = parts.compactMap { $0.count == 6 ? UInt32($0, radix: 16) : nil }
        guard parts.count == 3, colours.count == 3 else { return nil }
        self.init(accent: colours[0], glow: colours[1], ground: colours[2])
    }

    func theme(_ id: String, _ title: String) -> Theme { Theme(id: id, title: title, light: day, dark: night) }

    private static let enough = 4.6
    private static let white = Tint(0xFFFFFF)

    /// The two ends of a filled button and the words on it. A bright accent stays as it is at night
    /// and has dark words, since darkened for white ones it would turn grey.
    private var nightFills: (Tint, Tint, words: Tint) {
        let ink = Tint(0x0B0E16), end = Tint(accent).mixed(with: Tint(glow), 0.35)
        guard Tint(accent).contrast(to: Self.white) < 3.2, Tint(accent).contrast(to: ink) >= 6 else { return (fills.0, fills.1, Self.white) }
        return (Tint(accent), end.moved(to: Self.white, until: { $0.contrast(to: ink) >= 6 }), ink)
    }

    /// Dark enough for white words.
    private var fills: (Tint, Tint) {
        func dark(_ tint: Tint) -> Tint { tint.moved(to: Tint(0), until: { $0.contrast(to: Self.white) >= Self.enough }) }
        return (dark(Tint(accent)), dark(Tint(accent).mixed(with: Tint(glow), 0.35)))
    }

    private var night: [Theme.Role: Theme.Shade] {
        let words = Tint(0xC6C9D7)
        var ground = Tint(ground).moved(to: Tint(0), until: { $0.luminance <= 0.022 })
        var light = 0.26
        func pane(_ base: Tint) -> Tint { base.mixed(with: Self.white, Theme.nightCard) }
        // A dark accent makes the lit side the darker one.
        func lit() -> Tint { [pane(ground), pane(ground.mixed(with: Tint(accent), light))].max { $0.luminance < $1.luminance }! }
        // A light behind the words must not swallow them.
        // The brightest there is: a message on a lit pane. Its tint is never brighter than this.
        func message() -> Tint { lit().mixed(with: Self.white, 0.11) }
        while words.contrast(to: message()) < Self.enough, light > 0.06 { light -= 0.02 }
        while words.contrast(to: message()) < Self.enough, ground.luminance > 0.0005 { ground = ground.mixed(with: Tint(0), 0.1) }
        // A message of somebody else is tinted with it.
        let mark = Tint(accent).moved(to: Self.white, until: { $0.contrast(to: lit().mixed(with: $0, 0.11)) >= Self.enough })
        let (start, end, onFill) = nightFills
        return Theme.night.merging([
            .ground: ground.shade(), .lightOne: Tint(accent).shade(light), .lightTwo: Tint(glow).shade(light * 0.5), .lightThree: Tint(accent).shade(light * 0.6),
            .solid: ground.mixed(with: Self.white, 0.08).shade(), .bubble: mark.shade(0.11),
            .mark: mark.shade(), .mine: Tint(accent).deepMessage(mark: mark).shade(), .wash: mark.shade(0.11), .fillStart: start.shade(), .fillEnd: end.shade(), .onFill: onFill.shade()
        ]) { $1 }
    }

    private var day: [Theme.Role: Theme.Shade] {
        let ground = Self.white.mixed(with: Tint(ground), 0.08).mixed(with: Tint(accent), 0.03)
        let lit = ground.mixed(with: Tint(accent), 0.13).mixed(with: Self.white, Theme.dayCard)
        let (mark, mine) = Tint(accent).standingOut(on: lit.mixed(with: Tint(accent), 0.11), towards: Tint(0)).paleMessage
        let (start, end) = fills
        return Theme.day.merging([
            .ground: ground.shade(), .lightOne: Tint(accent).shade(0.13), .lightTwo: Tint(glow).shade(0.17), .lightThree: Tint(glow).shade(0.13),
            .mark: mark.shade(), .mine: mine.shade(), .bubble: Tint(accent).shade(0.09), .wash: Tint(accent).shade(0.10), .fillStart: start.shade(), .fillEnd: end.shade()
        ]) { $1 }
    }
}

/// A colour to reckon with.
struct Tint {
    var parts: SIMD3<Double>

    init(_ rgb: UInt32) { parts = SIMD3(Double(rgb >> 16 & 0xFF), Double(rgb >> 8 & 0xFF), Double(rgb & 0xFF)) / 255 }

    func mixed(with other: Tint, _ share: Double) -> Tint {
        var new = self
        new.parts += (other.parts - parts) * share
        return new
    }

    /// Step by step to another colour, no further than needed.
    func moved(to end: Tint, until isEnough: (Tint) -> Bool) -> Tint {
        for step in 0..<50 {
            let tint = mixed(with: end, Double(step) / 50)
            if isEnough(tint) { return tint }
        }
        return end
    }

    /// Moved until words in it can be read on `ground`.
    func standingOut(on ground: Tint, towards end: Tint) -> Tint { moved(to: end, until: { $0.contrast(to: ground) >= 4.6 }) }

    /// The ground of one's own messages at night: deep, so that the same words and links as everywhere
    /// can be read on it.
    func deepMessage(mark: Tint) -> Tint {
        let end = Tint(0x10131C)
        return mixed(with: end, 0.35).moved(to: end, until: { $0.contrast(to: Tint(0xC6C9D7)) >= 4.8 && $0.contrast(to: mark) >= 4.6 })
    }

    /// The same by day, for a colour that links are written in: a pale ground that still stands out
    /// on white, and links darkened until they can be read on it.
    var paleMessage: (mark: Tint, ground: Tint) {
        let white = Tint(0xFFFFFF)
        let ground = moved(to: white, until: { $0.contrast(to: white) <= 1.3 })
        return (standingOut(on: ground, towards: Tint(0)), ground)
    }

    var luminance: Double {
        func part(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(parts.x) + 0.7152 * part(parts.y) + 0.0722 * part(parts.z)
    }

    func contrast(to other: Tint) -> Double { (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05) }

    func shade(_ alpha: Double = 1) -> Theme.Shade {
        let bytes = (parts * 255).rounded(.toNearestOrAwayFromZero)
        return Theme.Shade(UInt32(bytes.x) << 16 | UInt32(bytes.y) << 8 | UInt32(bytes.z), alpha)
    }
}
