import SwiftUI

/// Asked before something that cannot be taken back. Without an `action` it only tells something.
public struct Question {
    let title: String
    let about: String
    let symbol: String
    let action: String
    let run: () -> Void

    public init(_ title: String, _ about: String, symbol: String, action: String, run: @escaping () -> Void) {
        (self.title, self.about, self.symbol, self.action, self.run) = (title, about, symbol, action, run)
    }

    public init(_ title: String, _ about: String, symbol: String) { self.init(title, about, symbol: symbol, action: "") {} }
}

public extension View {
    /// Asks while there is an `item`, and takes it away when it is answered.
    func asks<Item>(_ item: Binding<Item?>, _ question: @escaping (Item) -> Question) -> some View {
        modifier(Asking(question: item.wrappedValue.map(question)) { item.wrappedValue = nil })
    }

    func asks(_ isAsking: Binding<Bool>, _ question: @escaping () -> Question) -> some View {
        modifier(Asking(question: isAsking.wrappedValue ? question() : nil) { isAsking.wrappedValue = false })
    }
}

private struct Asking: ViewModifier {
    let question: Question?
    let done: () -> Void
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.sheet(isPresented: .init { question != nil } set: { if !$0 { done() } }) {
            if let question { QuestionCard(question: question, done: done).environment(\.theme, theme) }
        }
    }
}

struct QuestionCard: View {
    /// Stays as it was asked, also while the card goes away.
    @State var question: Question
    let done: () -> Void
    @Environment(\.theme) private var theme

    private var isAsking: Bool { !question.action.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: question.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.color(isAsking ? .red : .mark))
                .frame(width: 50, height: 50).background(theme.color(isAsking ? .redGround : .wash), in: Circle()).accessibilityHidden(true)
            Text(question.title).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.color(.text)).padding(.top, 14).accessibilityAddTraits(.isHeader)
            Text(question.about).font(TypeScale.body).foregroundStyle(theme.color(.secondary)).padding(.top, 6)
            HStack(spacing: 10) {
                if isAsking {
                    Button("Cancel", action: done).buttonStyle(QuietButtonStyle(isWide: true)).keyboardShortcut(.cancelAction)
                    // Not what Return does: it deletes or leaves something.
                    Button(question.action) { done(); question.run() }.buttonStyle(MainButtonStyle(isWide: true, isRed: true))
                } else {
                    Button("OK", action: done).buttonStyle(MainButtonStyle(isWide: true)).keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 20)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 320)
        .background(theme.color(.solid))
    }
}

/// One of a few, as a button that says which and opens the menu of the app to choose another.
public struct Choice<Value: Hashable>: View {
    private let label: String
    private let options: [(value: Value, title: String)]
    @Binding private var selection: Value
    @Environment(\.theme) private var theme

    public init(_ label: String, _ options: [(Value, String)], selection: Binding<Value>) {
        (self.label, self.options, _selection) = (label, options.map { (value: $0.0, title: $0.1) }, selection)
    }

    private var chosen: String { options.first { $0.value == selection }?.title ?? "" }

    public var body: some View {
        MenuButton { [options.map { option in MenuEntry(option.title, isChosen: option.value == selection) { selection = option.value } }] } label: {
            HStack(spacing: 7) {
                Text(chosen).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.color(.secondary))
            }
            .padding(.horizontal, 14).frame(height: Size.button).background(theme.color(.selected), in: Capsule()).contentShape(Capsule())
        }
        .fixedSize()
        .accessibilityLabel(label).accessibilityValue(chosen)
    }
}
