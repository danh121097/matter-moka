import AppKit
import Synchronization

/// On a Mac with two refresh rates the main run loop can deliver a 120 Hz view's
/// link at the other screen's 75 Hz. Only the clock runs on this private loop.
final class MeasurementClock: NSObject, Sendable {
    private struct State {
        var loop: CFRunLoop?
        var stopped = false
        var latest: Double?
    }

    private let state = Mutex(State())
    private let frame: @MainActor @Sendable (Double) -> Void

    @MainActor init(view: NSView, refresh: Int, frame: @escaping @MainActor @Sendable (Double) -> Void) {
        self.frame = frame
        super.init()
        // Transfer the new link once. Only its thread registers, reads and invalidates it.
        nonisolated(unsafe) let link = view.displayLink(target: self, selector: #selector(tick))
        Thread.detachNewThread { [self] in
            defer { link.invalidate() }
            let rate = Float(refresh)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
            link.add(to: .current, forMode: .common)
            let run = state.withLock { @Sendable state in
                guard !state.stopped else { return false }
                state.loop = CFRunLoopGetCurrent()
                return true
            }
            guard run else { return }
            CFRunLoopRun()
            state.withLock { $0.loop = nil }
        }
    }

    @MainActor func invalidate() {
        state.withLock { @Sendable state in
            guard !state.stopped else { return }
            state.stopped = true
            state.latest = nil
            guard let loop = state.loop else { return }
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(loop)
        }
    }

    /// A busy main actor skips ticks. Never queue a burst of catch-up scrolls.
    @objc private func tick(_ link: CADisplayLink) {
        let enqueue = state.withLock { state in
            guard !state.stopped else { return false }
            let enqueue = state.latest == nil
            state.latest = link.timestamp
            return enqueue
        }
        guard enqueue else { return }
        DispatchQueue.main.async { [self] in
            let stamp = state.withLock { @Sendable state in
                defer { state.latest = nil }
                return state.latest
            }
            if let stamp { frame(stamp) }
        }
    }
}
