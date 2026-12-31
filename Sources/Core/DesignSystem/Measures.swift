import SwiftUI

/// Few sizes; weight does the rest.
public enum TypeScale {
    public static let screen = Font.system(size: 26, weight: .bold)
    public static let title = Font.system(size: 15, weight: .semibold)
    public static let name = Font.system(size: 13.5, weight: .semibold)
    public static let body = Font.system(size: 13)
    public static let bodyStrong = Font.system(size: 13, weight: .semibold)
    public static let detail = Font.system(size: 11.5)
    public static let label = Font.system(size: 11.5, weight: .medium)
    public static let count = Font.system(size: 11, weight: .bold).monospacedDigit()
}

public enum Corner {
    public static let pane: CGFloat = 18
    public static let composer: CGFloat = 20
    public static let row: CGFloat = 10
    public static let popover: CGFloat = 16
}

public enum Size {
    public static let paneGap: CGFloat = 10
    /// Buttons with words, the ones a page begins with, and round ones with a sign.
    public static let button: CGFloat = 34, largeButton: CGFloat = 46, signButton: CGFloat = 30
    public static let sidebar: CGFloat = 236
    public static let thread: CGFloat = 380
    /// What the smallest window leaves for the channel. The sidebar and the thread only get wider than
    /// they are at first.
    public static let smallestChannel: CGFloat = 290
    public static let header: CGFloat = 58
    public static let sidebarRow: CGFloat = 30
    public static let window = CGSize(width: 1280, height: 800)
    public static let smallestWindow = CGSize(width: 950, height: 600)
}

/// Springs, so that a second click turns a movement around instead of waiting for it.
public enum Movement {
    public static let press = Animation.spring(response: 0.25, dampingFraction: 0.6)
    public static let morph = Animation.spring(response: 0.42, dampingFraction: 0.86)
    package static let quickDuration = 0.18
    public static let quick = Animation.easeInOut(duration: quickDuration)
    /// A plate that goes from one choice to the next, and pages that turn.
    public static let glide = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.32)
}

public extension View {
    /// Animates a movement when `value` changes. With Reduce Motion the change happens in place.
    func moves(_ movement: Animation, value: some Equatable) -> some View { modifier(Moves(movement: movement, value: value)) }
}

public extension EnvironmentValues {
    /// What the buttons of the window take from the start of a header that stands below them.
    @Entry var leadingRoom: CGFloat = 0
}

private struct Moves<Value: Equatable>: ViewModifier {
    let movement: Animation
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View { content.animation(reduceMotion ? nil : movement, value: value) }
}
