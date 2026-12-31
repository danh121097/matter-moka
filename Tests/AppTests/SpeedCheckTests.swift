import AppKit
import Testing
@testable import MatterMoka

@MainActor
struct SpeedCheckTests {
    @Test func pointerMovementDoesNotCountAsIdleWork() async throws {
        final class Window: NSWindow {
            var moves = 0
            override func sendEvent(_ event: NSEvent) {
                if event.type == .mouseMoved { moves += 1 }
                else { super.sendEvent(event) }
            }
        }

        let window = Window(contentRect: CGRect(x: -3000, y: 0, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.orderBack(nil)
        window.ignoresMouseEvents = true
        defer { window.close() }
        let move = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: CGPoint(x: 30, y: 30), modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        NSApplication.shared.sendEvent(move)
        #expect(window.moves == 1)
        await SpeedCheck.withoutHover {
            NSApplication.shared.sendEvent(move)
            #expect(window.moves == 1)
        }
        NSApplication.shared.sendEvent(move)
        #expect(window.moves == 2)
    }
}
