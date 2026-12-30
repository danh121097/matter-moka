import DesignSystem
import SwiftUI

/// Three dots that go up and down one after another. Only on the screen while somebody writes, so
/// nothing moves otherwise.
public struct TypingDots: View {
    private let size: CGFloat
    private let role: Theme.Role
    @State private var isUp = false
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 4, _ role: Theme.Role = .mark) { (self.size, self.role) = (size, role) }

    public var body: some View {
        HStack(spacing: size * 0.7) {
            ForEach(0..<3, id: \.self) { index in
                Circle().fill(theme.color(role)).frame(width: size, height: size)
                    .offset(y: isUp ? -size * 0.35 : size * 0.35)
                    .opacity(isUp ? 1 : 0.45)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45).repeatForever().delay(Double(index) * 0.15), value: isUp)
            }
        }
        .onAppear { isUp = true }
        .accessibilityLabel("Typing")
    }
}
