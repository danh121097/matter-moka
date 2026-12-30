import AppKit
import ChatCore
import QuartzCore

/// Measures the app from the inside on made-up messages and quits: `scripts/measure.sh` starts it
/// with `--sample <messages> --measure`.
@MainActor
final class SpeedCheck: NSObject {
    static let isWanted = CommandLine.arguments.contains("--measure")
    private var link: CADisplayLink?
    private var frames: [Double] = []
    private var last: Double = 0
    private var scroll: NSScrollView?
    private var step: CGFloat = -90
    private var refresh = 60

    func run(on store: ChatStore?) async {
        let start = Self.processStart
        setvbuf(stdout, nil, _IOLBF, 0)
        while Self.list == nil || Self.list!.numberOfRows == 0 { try? await Task.sleep(for: .milliseconds(2)) }
        // The next turn of the run loop has drawn it.
        await withCheckedContinuation { done in CATransaction.setCompletionBlock { done.resume() } }
        print(String(format: "open              %5.0f ms", Date.now.timeIntervalSince(start) * 1000))
        // The pointer of whoever sits at the Mac would count as use.
        NSApp.windows.forEach { $0.ignoresMouseEvents = true }
        try? await Task.sleep(for: .seconds(4))
        report("open, idle", cpu: await idle())
        if let store { await measureThreads(of: store) }
        await measureScrolling()
        try? await Task.sleep(for: .seconds(3))
        report("after scrolling", cpu: nil)
        NSApp.windows.first { $0.contentView != nil && $0.isVisible }?.close()
        try? await Task.sleep(for: .seconds(3))
        report("window closed", cpu: await idle())
        await measureReopening()
        exit(0)
    }

    /// As a click on the icon in the Dock.
    private func measureReopening() async {
        let start = Date.now
        _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        while Self.list?.window?.isVisible != true, Date.now.timeIntervalSince(start) < 5 { try? await Task.sleep(for: .milliseconds(5)) }
        print(Self.list?.window?.isVisible == true ? String(format: "open again        %5.0f ms", Date.now.timeIntervalSince(start) * 1000) : "open again        never")
    }

    /// Opening and closing a thread, as often as it takes to see the worst frames.
    private func measureThreads(of store: ChatStore) async {
        guard let table = Self.list, let link = track(table) else { return }
        try? await Task.sleep(for: .milliseconds(300))
        var gaps: [String: [Double]] = [:]
        for _ in 0..<6 {
            for name in ["thread opens", "thread closes"] {
                frames = []
                if name == "thread opens" {
                    guard let root = store.channel?.rows.last(where: { $0.kind == .message }) else { return }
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
        link.invalidate()
        for name in ["thread opens", "thread closes"] { report(name, frames: gaps[name] ?? []) }
        frames = []
        last = 0
    }

    /// Through the messages at 90 points a frame, faster than anybody reads.
    private func measureScrolling() async {
        guard let table = Self.list, let view = table.enclosingScrollView else { return }
        scroll = view
        guard let link = track(view) else { return }
        try? await Task.sleep(for: .seconds(6))
        link.invalidate()
        report("scrolling", frames: Array(frames.dropFirst(5)))
    }

    private func track(_ view: NSView) -> CADisplayLink? {
        refresh = view.window?.screen?.maximumFramesPerSecond ?? 60
        let link = view.displayLink(target: self, selector: #selector(frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(refresh), maximum: Float(refresh), preferred: Float(refresh))
        link.add(to: .main, forMode: .common)
        return link
    }

    private func report(_ what: String, frames: [Double]) {
        let sorted = frames.sorted(), what = what.padding(toLength: 18, withPad: " ", startingAt: 0)
        guard !sorted.isEmpty else { return print("\(what)no frames: the window was not on a screen") }
        let wanted = 1000 / Double(refresh)
        let late = sorted.filter { $0 > wanted * 1.5 }.count
        print(String(format: "%@%d frames on a %d Hz screen, median %.1f ms, 99%% %.1f ms, longest %.1f ms, late %.1f%%",
                     what, sorted.count, refresh, sorted[sorted.count / 2], sorted[sorted.count * 99 / 100], sorted.last!, Double(late) * 100 / Double(sorted.count)))
    }

    @objc private func frame(_ link: CADisplayLink) {
        if last > 0 { frames.append((link.timestamp - last) * 1000) }
        last = link.timestamp
        guard let scroll, let table = scroll.documentView else { return }
        var y = scroll.contentView.bounds.minY + step
        if y < 0 || y > table.frame.height - scroll.contentView.bounds.height { step = -step; y += 2 * step }
        scroll.contentView.setBoundsOrigin(CGPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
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
        func find(_ view: NSView) -> NSTableView? { view as? NSTableView ?? view.subviews.lazy.compactMap(find).first }
        return NSApp.windows.lazy.compactMap(\.contentView).compactMap(find).first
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
