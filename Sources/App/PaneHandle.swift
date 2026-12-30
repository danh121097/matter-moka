import DesignSystem
import SwiftUI

/// The gap between two panes, to make one of them wider. A double click gives it its first width back.
struct PaneHandle: View {
    @Binding var width: Double
    let first: CGFloat
    let range: ClosedRange<CGFloat>
    /// The pane is on the far side, so dragging to the left makes it wider.
    var isFar = false
    @State private var start: Double?
    @State private var isHovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        Capsule().fill(theme.color(.mark)).frame(width: 3, height: 46)
            .opacity(isHovered || start != nil ? 1 : 0)
            .frame(width: Size.paneGap)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .onHover { isHovered = $0 }
            .animation(Movement.quick, value: isHovered)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
                let from = start ?? min(max(width, range.lowerBound), range.upperBound)
                start = from
                width = min(max(from + drag.translation.width * (isFar ? -1 : 1), range.lowerBound), range.upperBound)
            }.onEnded { _ in start = nil })
            .onTapGesture(count: 2) { width = first }
            .accessibilityElement()
            .accessibilityLabel(isFar ? "Width of the thread" : "Width of the sidebar")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { width = min(max(width + ($0 == .increment ? 20 : -20), range.lowerBound), range.upperBound) }
    }
}
