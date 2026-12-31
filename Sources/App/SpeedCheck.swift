import AppKit
import ChatCore
import DesignSystem
import QuartzCore

/// Measures the app from the inside on made-up messages and quits: `scripts/measure.sh` starts it
/// with `--sample <messages> --measure`.
@MainActor
final class SpeedCheck {
    static let isWanted = CommandLine.arguments.contains("--measure")
    private var frames: [Double] = []
    private var last: Double = 0
    private var displays: [Double] = []
    private var scroll: NSScrollView?
    private var step: CGFloat = -90
    private var refresh = 60

    func run(on store: ChatStore) async {
        let start = Self.processStart
        setvbuf(stdout, nil, _IOLBF, 0)
        await Self.withoutHover {
            guard await firstDisplay() else { fail("open", "no visible messages") }
            print(String(format: "open              %5.0f ms", Date.now.timeIntervalSince(start) * 1000))
            NSApp.windows.forEach { $0.ignoresMouseEvents = true }
            try? await Task.sleep(for: .seconds(4))
            report("open, idle", cpu: await idle())
            await measureThreads(of: store)
            await measureScrolling()
            try? await Task.sleep(for: .seconds(3))
            report("after scrolling", cpu: nil)
            guard let window = Self.list?.window else { fail("window closed", "window already closed") }
            window.close()
            try? await Task.sleep(for: .seconds(3))
            report("window closed", cpu: await idle())
            await measureReopening()
            print("peak bytes       ", Self.use.ledger_phys_footprint_peak)
        }
        exit(0)
    }

    /// Tracking areas can still receive pointer movement in a click-through window.
    /// Keep the person using the Mac out of the sample's measurements.
    static func withoutHover(_ measure: () async -> Void) async {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited]) { _ in nil }
        defer { monitor.map(NSEvent.removeMonitor) }
        await measure()
    }

    /// A transaction completion can wait for a placeholder's entire animation.
    private func firstDisplay(within timeout: Duration = .seconds(60)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while .now < deadline, !Task.isCancelled {
            if let table = Self.list, table.numberOfRows > 0, let window = table.window, window.isVisible {
                // Keep the sample on the fastest available display even when
                // the pointer or another app is on a slower one.
                if let current = window.screen,
                   let screen = NSScreen.screens.max(by: { $0.maximumFramesPerSecond < $1.maximumFramesPerSecond }),
                   screen.maximumFramesPerSecond > current.maximumFramesPerSecond {
                    let area = screen.visibleFrame, size = window.frame.size
                    window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
                }
                window.displayIfNeeded()
                await withCheckedContinuation { done in afterDisplay { done.resume() } }
                return true
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return false
    }

    /// Wait for visible messages again, as on first launch.
    private func measureReopening() async {
        guard Self.list == nil else { fail("open again", "window did not close") }
        let start = Date.now
        do {
            try AppDelegate.requestReopen()
        } catch {
            fail("open again", "event failed (\((error as NSError).code))")
        }
        guard await firstDisplay(within: .seconds(5)) else { fail("open again", "no visible messages") }
        print(String(format: "open again        %5.0f ms", Date.now.timeIntervalSince(start) * 1000))
    }

    /// Opening and closing a thread, as often as it takes to see the worst frames.
    private func measureThreads(of store: ChatStore) async {
        guard let table = Self.list else { fail("thread opens", "no visible list") }
        let link = track(table)
        defer { link.invalidate() }
        try? await Task.sleep(for: .milliseconds(300))
        var gaps: [String: [Double]] = [:]
        for _ in 0..<6 {
            for name in ["thread opens", "thread closes"] {
                frames = []
                if name == "thread opens" {
                    guard let root = store.channel?.rows.last(where: { $0.kind == .message }) else { fail(name, "no message") }
                    store.open(thread: root.id)
                    // The server takes a moment to answer.
                    try? await Task.sleep(for: .milliseconds(60))
                    store.fillThread()
                } else {
                    store.closeThread()
                }
                try? await Task.sleep(for: .milliseconds(700))
                gaps[name, default: []] += frames
            }
        }
        for name in ["thread opens", "thread closes"] { report(name, frames: gaps[name] ?? []) }
        frames = []
        last = 0
    }

    /// Through the messages at 90 points a frame, faster than anybody reads.
    private func measureScrolling() async {
        guard let table = Self.list, let view = table.enclosingScrollView else { fail("scrolling", "no visible list") }
        scroll = view
        let link = track(view)
        let before = Self.cpu
        try? await Task.sleep(for: .seconds(6), tolerance: .zero)
        link.invalidate()
        let milliseconds = (Self.cpu - before) * 1000
        scroll = nil
        guard view.window?.isVisible == true else { fail("scrolling", "window closed") }
        report("scrolling", frames: Array(frames.dropFirst(5)))
        let gaps = zip(displays, displays.dropFirst()).map { ($1 - $0) * 1000 }
        report("display passes", frames: Array(gaps.dropFirst(5)))
        // The first callback scrolls too, before there is an interval to record.
        let count = frames.count + 1
        print(String(format: "scroll CPU        %5.0f ms over %d frames, %.3f ms/frame", milliseconds, count, milliseconds / Double(count)))
    }

    private func track(_ view: NSView) -> MeasurementClock {
        refresh = view.window?.screen?.maximumFramesPerSecond ?? 60
        return MeasurementClock(view: view, refresh: refresh) { [self] in frame($0) }
    }

    private func fail(_ what: String, _ reason: String) -> Never {
        print(what.padding(toLength: 18, withPad: " ", startingAt: 0) + reason)
        exit(1)
    }

    private func report(_ what: String, frames: [Double]) {
        let sorted = frames.sorted(), what = what.padding(toLength: 18, withPad: " ", startingAt: 0)
        guard !sorted.isEmpty else { fail(what, "no frames: keep the screen awake and the window visible") }
        let wanted = 1000 / Double(refresh)
        let late = sorted.filter { $0 > wanted * 1.5 }.count
        print(String(format: "%@%d frames on a %d Hz screen, median %.1f ms, 99%% %.1f ms, longest %.1f ms, late %.1f%%",
                     what, sorted.count, refresh, sorted[sorted.count / 2], sorted[sorted.count * 99 / 100], sorted.last!, Double(late) * 100 / Double(sorted.count)))
    }

    private func frame(_ stamp: Double) {
        if last > 0 { frames.append((stamp - last) * 1000) }
        last = stamp
        guard let scroll, let table = scroll.documentView else { return }
        var y = scroll.contentView.bounds.minY + step
        if y < 0 || y > table.frame.height - scroll.contentView.bounds.height { step = -step; y += 2 * step }
        scroll.contentView.setBoundsOrigin(CGPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        // Check that the main loop also finishes drawing at the requested cadence.
        afterDisplay { [self] in displays.append(CACurrentMediaTime()) }
    }

    /// Share of one core over five seconds.
    private func idle() async -> Double {
        let before = Self.cpu
        try? await Task.sleep(for: .seconds(5))
        return (Self.cpu - before) / 5 * 100
    }

    private func report(_ state: String, cpu: Double?) {
        let memory = String(format: "%5.0f MB", Double(Self.use.phys_footprint) / 1_048_576)
        print(state.padding(toLength: 18, withPad: " ", startingAt: 0) + memory + String(format: "   peak %4.0f MB", Double(Self.use.ledger_phys_footprint_peak) / 1_048_576) + (cpu.map { String(format: "   %.2f%% of a core", $0) } ?? ""))
    }

    private static var list: NSTableView? {
        func find(_ view: NSView) -> NSTableView? {
            guard !view.isHidden else { return nil }
            return view as? NSTableView ?? view.subviews.lazy.compactMap(find).first
        }
        return NSApp.windows.lazy.filter(\.isVisible).compactMap(\.contentView).compactMap(find).first
    }

    /// As Activity Monitor counts it.
    private static var use: task_vm_info_data_t {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return info
    }

    private static var cpu: Double {
        var use = rusage()
        getrusage(RUSAGE_SELF, &use)
        return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec) + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1_000_000
    }

    private static var processStart: Date {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let time = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
    }
}
