import AppKit
import DesignSystem

/// Puts the three buttons of the window inside the pane below them. macOS has no setting for their
/// place and puts them back whenever it lays the title bar out, so this follows it.
@MainActor
final class WindowLights: NSObject {
    /// From the corner of the window to the first button, and to the middle of all three.
    static let place = CGPoint(x: 24, y: 29)
    private weak var window: NSWindow?

    init(_ window: NSWindow) {
        self.window = window
        super.init()
        for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification, NSWindow.didChangeOcclusionStateNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(put), name: name, object: window)
        }
        // The title bar moves them without a word to anybody.
        if let button = window.standardWindowButton(.closeButton) {
            button.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(put), name: NSView.frameDidChangeNotification, object: button)
        }
        // Or it only gets its own height back, as between light and dark, and they go up with it.
        if let holder = window.standardWindowButton(.closeButton)?.superview?.superview {
            holder.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(put), name: NSView.frameDidChangeNotification, object: holder)
        }
        put()
    }

    @objc private func put() {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
        guard buttons.count == 3, let bar = buttons[0].superview, let holder = bar.superview else { return }
        // Outside of the bar they could not be clicked.
        let height = Self.place.y * 2
        let frame = CGRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
        if holder.frame != frame { holder.frame = frame }
        let step = buttons[1].frame.minX - buttons[0].frame.minX
        for (index, button) in buttons.enumerated() {
            let origin = CGPoint(x: Self.place.x + CGFloat(index) * step, y: ((bar.bounds.height - button.frame.height) / 2).rounded())
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }
}
