import AppKit
import Testing
@testable import MatterMoka

@MainActor
struct WindowLightsTests {
    /// macOS lays the title bar out again on its own, for one when the window changes between light and dark.
    @Test func theButtonsStayInTheirPlace() async throws {
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 900, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        defer { window.close() }
        let lights = WindowLights(window), button = try #require(window.standardWindowButton(.closeButton))
        let holder = try #require(button.superview?.superview)
        func middle() -> CGPoint {
            let box = button.convert(button.bounds, to: nil)
            return CGPoint(x: box.minX, y: window.frame.height - box.midY)
        }
        window.orderBack(nil)
        #expect(abs(middle().y - WindowLights.place.y) <= 1 && middle().x == WindowLights.place.x)
        for name in [NSAppearance.Name.darkAqua, .aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            window.layoutIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
            #expect(abs(middle().y - WindowLights.place.y) <= 1, "\(name.rawValue): \(middle()), \(holder.frame)")
        }
        // As macOS does it: the bar gets its own height back, and the buttons keep their place in it.
        holder.frame = CGRect(x: 0, y: window.frame.height - 32, width: window.frame.width, height: 32)
        try await Task.sleep(for: .milliseconds(60))
        #expect(abs(middle().y - WindowLights.place.y) <= 1, "\(middle()), \(holder.frame)")
        withExtendedLifetime(lights) {}
    }
}
