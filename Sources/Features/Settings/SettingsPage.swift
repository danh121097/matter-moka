import ChatCore
import DesignSystem
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general, profile, security

    public var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .profile: "person.crop.circle"
        case .security: "lock"
        }
    }
}

/// Everything the person can choose, on one page in the place of a conversation.
public struct SettingsPage: View {
    private let store: ChatStore
    @Binding private var tab: SettingsTab?
    private let signOut: () -> Void
    @Environment(\.theme) private var theme
    @State private var isScrolled = false
    @Environment(\.leadingRoom) private var leadingRoom

    /// Without a `tab` the page is closed.
    public init(store: ChatStore, tab: Binding<SettingsTab?>, signOut: @escaping () -> Void) {
        (self.store, _tab, self.signOut) = (store, tab, signOut)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(TypeScale.title).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                Spacer()
                SignButton("xmark", label: "Close settings") { tab = nil }.keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 22 + leadingRoom)
            .padding(.trailing, 14)
            .frame(height: Size.header)
            .overlay { tabs }
            .overlay(alignment: .bottom) { HeaderLine(isShown: isScrolled) }
            .contentShape(.rect)
            .gesture(WindowDragGesture())
            // The old page goes at once, or both would stand below each other for a moment.
            ScrollView {
                VStack(spacing: 16) {
                    switch tab ?? .general {
                    case .general: GeneralCards(store: store, signOut: signOut)
                    case .profile: ProfileCards(store: store)
                    case .security: SecurityCards(mine: store.mine)
                    }
                }
                .frame(maxWidth: 680)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 1 } action: { isScrolled = $1 }
            .id(tab)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
            .animation(Movement.quick, value: tab)
        }
        .pane()
        .onChange(of: tab) { store.mine.leave() }
        .onDisappear(perform: store.mine.leave)
    }

    private var tabs: some View {
        Segments(SettingsTab.allCases.map { .init($0, $0.title, symbol: $0.symbol) }, selection: .init { tab ?? .general } set: { tab = $0 })
    }
}
