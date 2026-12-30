import SwiftUI

/// One thing a menu can do, or a list of them behind it.
public struct MenuEntry: Identifiable {
    public let id = UUID()
    let title: String
    let symbol: String
    let isRed: Bool
    let isChosen: Bool
    let children: [MenuEntry]
    let run: () -> Void

    /// Without a `symbol` the words stand alone, as in a list to choose from.
    public init(_ title: String, _ symbol: String = "", isRed: Bool = false, isChosen: Bool = false, run: @escaping () -> Void) {
        (self.title, self.symbol, self.isRed, self.isChosen, children, self.run) = (title, symbol, isRed, isChosen, [], run)
    }

    public init(_ title: String, _ symbol: String, children: [MenuEntry]) {
        (self.title, self.symbol, isRed, isChosen, self.children, run) = (title, symbol, false, false, children, {})
    }
}

/// The menus of the app, all in one look: groups of lines on one plate. A line with more behind it
/// slides them in, so nothing opens beside it.
public struct ActionMenu: View {
    private let groups: [[MenuEntry]]
    private let close: () -> Void
    @State private var inside: MenuEntry?
    @Environment(\.theme) private var theme

    public init(_ groups: [[MenuEntry]], close: @escaping () -> Void) { (self.groups, self.close) = (groups.filter { !$0.isEmpty }, close) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let inside {
                VStack(alignment: .leading, spacing: 0) {
                    MenuLine(title: inside.title, isStrong: true) { Image(systemName: "chevron.left") } action: { self.inside = nil }
                    MenuDivider()
                    ScrollView {
                        VStack(spacing: 0) { ForEach(inside.children, content: line) }
                    }
                    .frame(maxHeight: 280)
                    .fixedSize(horizontal: false, vertical: true)
                    .scrollIndicators(.never)
                }
                .transition(.offset(x: 24).combined(with: .opacity))
            } else {
                if groups.reduce(0, { $0 + $1.count }) > 14 { ScrollView { lines }.frame(height: 420).scrollIndicators(.never) } else { lines.transition(.offset(x: -24).combined(with: .opacity)) }
            }
        }
        .padding(.vertical, 7)
        .frame(width: 236)
        .clipped()
        .moves(Movement.glide, value: inside?.id)
    }

    private var lines: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { MenuDivider() }
                ForEach(group, content: line)
            }
        }
    }

    private func line(_ entry: MenuEntry) -> some View {
        MenuLine(title: entry.title, isChosen: entry.isChosen, isRed: entry.isRed, hasMore: !entry.children.isEmpty) { if !entry.symbol.isEmpty { Image(systemName: entry.symbol) } } action: {
            if entry.children.isEmpty {
                close()
                entry.run()
            } else {
                inside = entry
            }
        }
    }
}

/// A button that opens a menu of the app beside it.
public struct MenuButton<Label: View>: View {
    private let groups: () -> [[MenuEntry]]
    private let edge: Edge
    private let label: Label
    @State private var isOpen = false
    @Environment(\.theme) private var theme

    public init(edge: Edge = .bottom, _ groups: @escaping () -> [[MenuEntry]], @ViewBuilder label: () -> Label) {
        (self.edge, self.groups, self.label) = (edge, groups, label())
    }

    public var body: some View {
        Button { isOpen = true } label: { label }
            .buttonStyle(.bare)
            .popover(isPresented: $isOpen, arrowEdge: edge) { ActionMenu(groups()) { isOpen = false }.environment(\.theme, theme) }
    }
}

public struct MenuDivider: View {
    @Environment(\.theme) private var theme

    public init() {}
    public var body: some View { theme.color(.line).frame(height: 1).padding(.vertical, 6) }
}

public struct MenuLine<Sign: View>: View {
    private let title: String
    private let keys: String
    private let isChosen: Bool
    private let isRed: Bool
    private let isStrong: Bool
    private let hasMore: Bool
    private let sign: Sign
    private let action: () -> Void
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    public init(title: String, keys: String = "", isChosen: Bool = false, isRed: Bool = false, isStrong: Bool = false, hasMore: Bool = false,
                @ViewBuilder sign: () -> Sign, action: @escaping () -> Void) {
        (self.title, self.keys, self.isChosen, self.isRed, self.isStrong, self.hasMore, self.action) = (title, keys, isChosen, isRed, isStrong, hasMore, action)
        self.sign = sign()
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                sign.font(.system(size: 13, weight: .medium)).foregroundStyle(theme.color(isRed ? .red : .secondary)).frame(width: 20)
                Text(title).font(isStrong ? TypeScale.bodyStrong : TypeScale.body).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if isChosen { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.color(.mark)) }
                if !keys.isEmpty { Text(keys).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary)) }
                if hasMore { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.color(.tertiary)) }
            }
            .foregroundStyle(theme.color(isRed ? .red : .text))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(theme.color(isRed ? .redGround : .hover).opacity(isHovered ? 1 : 0), in: .rounded(9))
            .contentShape(.rect)
        }
        .buttonStyle(.bare)
        .padding(.horizontal, 6)
        .onHover { isHovered = $0 }
        .animation(Movement.quick, value: isHovered)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

public extension View {
    /// The app's own menu on a right click, beside what was clicked.
    func actionMenu(_ groups: @escaping () -> [[MenuEntry]]) -> some View { modifier(ActionMenuOnClick(groups: groups)) }
}

private struct ActionMenuOnClick: ViewModifier {
    let groups: () -> [[MenuEntry]]
    @State private var place: CGRect?
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .overlay { RightClick { place = CGRect(origin: $0, size: CGSize(width: 1, height: 1)) } }
            .popover(isPresented: .init { place != nil } set: { if !$0 { place = nil } }, attachmentAnchor: .rect(.rect(place ?? .zero)), arrowEdge: .trailing) {
                ActionMenu(groups()) { place = nil }.environment(\.theme, theme)
            }
            .accessibilityAction(.showMenu) { place = CGRect(x: 20, y: 10, width: 1, height: 1) }
    }
}

/// Lets every click through but the one that asks for a menu.
private struct RightClick: NSViewRepresentable {
    let clicked: (CGPoint) -> Void

    func makeNSView(context _: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context _: Context) { view.clicked = clicked }

    final class Catcher: NSView {
        var clicked: (CGPoint) -> Void = { _ in }
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let asks = event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control)
            return asks ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) { clicked(convert(event.locationInWindow, from: nil)) }
        override func mouseDown(with event: NSEvent) { clicked(convert(event.locationInWindow, from: nil)) }
    }
}
