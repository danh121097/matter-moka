import SwiftUI

/// A few choices side by side with one plate that slides to the chosen one.
public struct Segments<Value: Hashable>: View {
    public struct Choice {
        let value: Value
        let title: String
        let symbol: String?
        let count: Int

        /// `count` is how many wait there; 0 shows nothing.
        public init(_ value: Value, _ title: String, symbol: String? = nil, count: Int = 0) { (self.value, self.title, self.symbol, self.count) = (value, title, symbol, count) }
    }

    private let choices: [Choice]
    private let height: CGFloat
    private let isFilling: Bool
    @Binding private var selection: Value
    /// Where the plate stands. It follows a frame later, once what the choice opens has been made, so
    /// that nothing holds it up on its way.
    @State private var plate: Value
    /// Only then does it move. What else moves around it, such as the page it comes with, leaves it where it is.
    @State private var isGliding = false
    @Namespace private var places
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `isFilling` shares the whole width out evenly.
    public init(_ choices: [Choice], selection: Binding<Value>, height: CGFloat = 30, isFilling: Bool = false) {
        (self.choices, self.height, self.isFilling, _selection) = (choices, height, isFilling, selection)
        _plate = State(initialValue: selection.wrappedValue)
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let isOpen = choice.value == selection
                Button { selection = choice.value } label: {
                    HStack(spacing: isFilling ? 4 : 6) {
                        if let symbol = choice.symbol { Image(systemName: symbol) }
                        Text(choice.title).fixedSize()
                        if choice.count > 0 {
                            Text(choice.count > 99 ? "99+" : "\(choice.count)").font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(theme.color(.mark))
                                .padding(.horizontal, 5).frame(minWidth: 16, minHeight: 16).background(theme.color(.wash), in: Capsule())
                        }
                    }
                    .font(height > 26 ? TypeScale.bodyStrong : TypeScale.label)
                    .foregroundStyle(theme.color(isOpen ? .text : .secondary))
                    .lineLimit(1)
                    .padding(.horizontal, isFilling ? 1 : height > 26 ? 14 : 11)
                    .frame(maxWidth: isFilling ? .infinity : nil)
                    .frame(height: height)
                    .contentShape(Capsule())
                }
                .buttonStyle(.bare)
                .matchedGeometryEffect(id: choice.value, in: places)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
        }
        .background { Color.clear.glassEffect(.regular.tint(theme.color(.selected)), in: Capsule()).matchedGeometryEffect(id: plate, in: places, isSource: false).transaction { if !isGliding { $0.animation = nil } } }
        .padding(3)
        .background(theme.color(.raised), in: Capsule())
        .onChange(of: selection) {
            Task {
                try? await Task.sleep(for: .milliseconds(12))
                isGliding = true
                withAnimation(reduceMotion ? nil : Movement.glide) { plate = selection } completion: { isGliding = false }
            }
        }
    }
}
