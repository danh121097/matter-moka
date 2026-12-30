import AppKit
import SwiftUI

public extension View {
    /// Escape goes to this view before anything else while it is there: before what has the cursor,
    /// and before the button that closes a thread behind it.
    func onEscape(perform action: @escaping () -> Void) -> some View { background { EscapeKey(action: action).accessibilityHidden(true) } }
}

private struct EscapeKey: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context _: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context _: Context) { view.action = action }

    final class Watcher: NSView {
        var action: () -> Void = {}
        private var monitor: Any?

        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            monitor.map(NSEvent.removeMonitor)
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.takes(event) ?? false } ? nil : event
            }
        }

        private func takes(_ event: NSEvent) -> Bool {
            guard event.keyCode == 53, let window, event.window === window, window.attachedSheet == nil else { return false }
            // In the middle of a word it ends the word.
            if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
            action()
            return true
        }
    }
}
