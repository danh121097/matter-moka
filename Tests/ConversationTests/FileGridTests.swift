import AppKit
import ChatBridge
import DesignSystem
import Testing
@testable import ChatCore
@testable import ConversationFeature

@MainActor
struct FileGridTests {
    private func files(_ count: Int) -> [SharedFile] {
        let file = sampleRows(count: 200).lazy.flatMap(\.files).first { $0.kind == .image }!
        return (0..<count).map { n in
            var file = file
            (file.id, file.name) = ("f\(n)", "\(n).png")
            return SharedFile(file: file, postId: "p\(n)", author: "Lena", timeMs: Int64(n))
        }
    }

    /// All of them once stayed, with their pictures, also after the page was closed.
    @Test func onlyWhatIsInSightExistsAndNothingStays() async {
        weak var kept: FileGridController?
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 900, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        await {
            let grid = FileGridController(store: .sample(messages: 1))
            kept = grid
            window.contentView = grid.scroll
            window.orderBack(nil)
            var opened: String?
            grid.open = { opened = $0.file.id }
            grid.show(files(300), isList: false, look: FileLook(theme: .blue, isDark: true))
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(100))
            let tiles = grid.grid.visibleItems().compactMap { $0.view as? FileTile }
            #expect(!tiles.isEmpty && grid.grid.subviews.count < 60)
            _ = grid.grid.item(at: 0)?.view.accessibilityPerformPress()
            #expect(opened == "f0")
            window.contentView = nil
            grid.end()
        }()
        for _ in 0..<50 where kept != nil { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(kept == nil)
    }
}
