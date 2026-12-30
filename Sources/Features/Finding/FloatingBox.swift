import AppKit
import DesignSystem
import SwiftUI

/// A box of glass in the middle of the messages. Its top stays where it is when it gets longer. A click beside it or Escape closes it.
struct FloatingBox<Content: View>: View {
    let close: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme
    @Environment(\.besideMessages) private var beside

    var body: some View {
        GeometryReader { space in
            let room = space.size.width - beside.leading - beside.trailing
            ZStack(alignment: .top) {
                // What is behind stays as bright as it was: the glass and its shadow are enough.
                Color.clear.contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
                VStack(spacing: 0) { content }
                    .frame(width: min(680, room - 40))
                    .background { Color.clear.glassEffect(.regular.tint(theme.color(.solid).opacity(0.55)), in: .rounded(26)) }
                    .clipShape(.rounded(26))
                    .overlay { RoundedRectangle.rounded(26).strokeBorder(theme.color(.edge), lineWidth: 1).allowsHitTesting(false) }
                    .shadow(color: .black.opacity(0.24), radius: 30, y: 14)
                    // In the middle for one about 470 high, which most are.
                    .padding(.top, max(50, (space.size.height - 470) / 2))
                    .frame(width: room)
                    .offset(x: (beside.leading - beside.trailing) / 2)
            }
        }
        .onEscape(perform: close)
        .accessibilityAddTraits(.isModal)
    }
}

extension View {
    /// Puts the cursor into the box of a panel. What had it before, such as the message one was
    /// writing, does not let go of it by itself.
    func takesCursor(_ isTyping: FocusState<Bool>.Binding) -> some View {
        task {
            NSApp.keyWindow?.makeFirstResponder(nil)
            isTyping.wrappedValue = true
        }
    }
}
