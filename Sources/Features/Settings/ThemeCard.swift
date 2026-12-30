import AppKit
import ChatLooks
import DesignSystem
import SwiftUI

struct ThemeCard: View {
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system
    @AppStorage(Preferences.theme) private var chosen = Theme.blue.id
    /// The person's own, one recipe a line.
    @AppStorage(Preferences.ownThemes) private var saved = ""
    /// The one that is being mixed, and what was chosen before.
    @State private var mixing: ThemeRecipe?
    @State private var before = Theme.blue.id
    @State private var problem: String?
    @Environment(\.theme) private var theme

    private var own: [ThemeRecipe] { saved.split(separator: "\n").compactMap { ThemeRecipe(id: String($0)) } }

    var body: some View {
        Card(title: "Look") {
            Segments(Appearance.allCases.map { .init($0, $0.title, symbol: $0.symbol) }, selection: $appearance)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 14) {
                ForEach(Theme.all) { choice in ThemeTile(theme: choice, isChosen: chosen == choice.id) { pick(choice.id) } }
                ForEach(Array(own.enumerated()), id: \.element.id) { index, recipe in
                    ThemeTile(theme: .saved(recipe.id, title: "Mine \(index + 1)"), isChosen: chosen == recipe.id) { pick(recipe.id) }
                        .actionMenu { menu(for: recipe) }
                }
                NewTile { begin(ThemeRecipe(accent: 0x7A5CFF, glow: 0x2FD8FF, ground: 0x15172B)) }
            }
            if mixing != nil { mixer.transition(.offset(y: -8).combined(with: .opacity)) }
            HStack(spacing: 8) {
                Button("Paste a theme") { paste() }.buttonStyle(QuietButtonStyle())
                if own.contains(where: { $0.id == chosen }), mixing == nil {
                    Button("Change it") { ThemeRecipe(id: chosen).map(begin) }.buttonStyle(QuietButtonStyle())
                    Button("Copy to share") { copy(chosen) }.buttonStyle(QuietButtonStyle())
                }
                if let problem { Text(problem).font(TypeScale.detail).foregroundStyle(theme.color(.red)).transition(.opacity) }
            }
        }
        .moves(Movement.morph, value: mixing == nil)
        .moves(Movement.morph, value: saved)
        .onDisappear(perform: cancel)
    }

    // MARK: Mixing

    /// The whole app shows the theme while it is mixed, which says more than any preview.
    private var mixer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 22) {
                well("Accent", \.accent)
                well("Second light", \.glow)
                well("Background", \.ground)
                Button("Surprise me", systemImage: "dice") { mix(.random()) }.buttonStyle(QuietButtonStyle())
            }
            HStack {
                Text("Shades are adjusted by themselves so that words stay readable.").font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(QuietButtonStyle())
                Button("Keep", action: keep).buttonStyle(MainButtonStyle())
            }
        }
        .padding(16)
        .background(theme.color(.hover), in: .rounded(16))
    }

    private func well(_ title: String, _ part: WritableKeyPath<ThemeRecipe, UInt32>) -> some View {
        HStack(spacing: 8) {
            ColorPicker("", selection: .init { Color(rgb: mixing?[keyPath: part] ?? 0) } set: { colour in
                guard var recipe = mixing, let rgb = colour.rgb else { return }
                recipe[keyPath: part] = rgb
                mix(recipe)
            }, supportsOpacity: false).labelsHidden().clickable().accessibilityLabel(title)
            Text(title).font(TypeScale.body).foregroundStyle(theme.color(.text))
        }
    }

    private func pick(_ id: String) {
        mixing = nil
        problem = nil
        chosen = id
    }

    private func begin(_ recipe: ThemeRecipe) {
        if mixing == nil { before = chosen }
        mix(recipe)
    }

    private func mix(_ recipe: ThemeRecipe) {
        problem = nil
        mixing = recipe
        chosen = recipe.id
    }

    private func cancel() {
        guard mixing != nil else { return }
        mixing = nil
        chosen = before
    }

    private func keep() {
        guard let recipe = mixing else { return }
        // Changing one of them puts the new one in its place.
        var all = own.filter { $0 != recipe }
        if let old = all.firstIndex(where: { $0.id == before }) { all[old] = recipe } else { all.append(recipe) }
        saved = all.map(\.id).joined(separator: "\n")
        mixing = nil
    }

    // MARK: Sharing

    private func menu(for recipe: ThemeRecipe) -> [[MenuEntry]] {
        [[MenuEntry("Change", "slider.horizontal.3") { pick(recipe.id); begin(recipe) }, MenuEntry("Copy to share", "doc.on.doc") { copy(recipe.id) }],
         [MenuEntry("Delete", "trash", isRed: true) {
             if chosen == recipe.id { pick(Theme.blue.id) }
             saved = own.filter { $0 != recipe }.map(\.id).joined(separator: "\n")
         }]]
    }

    private func copy(_ id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
    }

    private func paste() {
        guard let recipe = NSPasteboard.general.string(forType: .string).flatMap(ThemeRecipe.init) else {
            problem = "Copy a theme first. It looks like own:7A5CFF-2FD8FF-15172B."
            return
        }
        if !own.contains(recipe) { saved = (own + [recipe]).map(\.id).joined(separator: "\n") }
        pick(recipe.id)
    }
}

/// A theme as a small window: its lights, a sidebar and two messages.
private struct ThemeTile: View {
    let theme: Theme
    let isChosen: Bool
    let choose: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var now

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 7) {
                ZStack {
                    theme.color(.ground)
                    LinearGradient(colors: [theme.color(.lightOne), .clear, theme.color(.lightTwo)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    HStack(spacing: 5) {
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(theme.color(.mine)).frame(height: 7)
                            ForEach([0.8, 0.6, 0.7], id: \.self) { share in Capsule().fill(theme.color(.faint)).opacity(0.6).frame(width: 20 * share, height: 3) }
                            Spacer(minLength: 0)
                        }
                        .padding(5).frame(width: 32).background(theme.color(.card), in: .rounded(6))
                        VStack(spacing: 5) {
                            Capsule().fill(theme.color(.bubble)).frame(width: 34, height: 10).frame(maxWidth: .infinity, alignment: .leading)
                            Capsule().fill(theme.color(.mine)).frame(width: 30, height: 10).frame(maxWidth: .infinity, alignment: .trailing)
                            Capsule().fill(theme.color(.bubble)).frame(width: 24, height: 10).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(6).frame(maxHeight: .infinity).background(theme.color(.card), in: .rounded(6))
                    }
                    .padding(6)
                }
                .frame(height: 70)
                .clipShape(.rounded(12))
                .overlay { RoundedRectangle.rounded(12).strokeBorder(now.color(.line), lineWidth: 1) }
                .padding(3)
                .overlay { RoundedRectangle.rounded(15).strokeBorder(theme.color(.mark), lineWidth: 2).opacity(isChosen ? 1 : 0) }
                .scaleEffect(isHovered ? 1.03 : 1)
                Text(theme.title).font(TypeScale.label).foregroundStyle(now.color(isChosen ? .text : .secondary)).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .onHover { isHovered = $0 }
        .moves(Movement.quick, value: isHovered)
        .animation(Movement.quick, value: isChosen)
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct NewTile: View {
    let make: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: make) {
            VStack(spacing: 7) {
                RoundedRectangle.rounded(12).strokeBorder(theme.color(.faint), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .overlay { Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.color(.secondary)) }
                    .frame(height: 70).padding(3)
                Text("Make your own").font(TypeScale.label).foregroundStyle(theme.color(.secondary))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
    }
}

private extension ThemeRecipe {
    static func random() -> ThemeRecipe {
        let hue = Double.random(in: 0..<1)
        func colour(_ turn: Double, _ strength: Double, _ light: Double) -> UInt32 {
            Color(hue: (hue + turn).truncatingRemainder(dividingBy: 1), saturation: strength, brightness: light).rgb ?? 0
        }
        return ThemeRecipe(accent: colour(0, .random(in: 0.6...0.95), 0.95), glow: colour(.random(in: 0.08...0.45), 0.7, 1), ground: colour(.random(in: -0.05...0.1) + 1, 0.5, 0.18))
    }
}

private extension Color {
    init(rgb: UInt32) { self.init(.sRGB, red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255) }

    var rgb: UInt32? {
        guard let colour = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func byte(_ part: CGFloat) -> UInt32 { UInt32(max(0, min(255, (part * 255).rounded()))) }
        return byte(colour.redComponent) << 16 | byte(colour.greenComponent) << 8 | byte(colour.blueComponent)
    }
}
