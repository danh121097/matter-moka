import AVKit
import ChatCore

/// Plays one film or sound where it stands in the list, with the controls of macOS.
@MainActor
final class InlinePlayer {
    let file: FileRow
    let view = AVPlayerView()

    init(_ file: FileRow, at place: URL) {
        self.file = file
        view.player = AVPlayer(url: place)
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = file.kind == .film
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.setAccessibilityLabel(file.name)
        view.player?.play()
    }

    /// Whether macOS knows how to play it.
    nonisolated static func canPlay(_ place: URL) async -> Bool { (try? await AVURLAsset(url: place).load(.isPlayable)) ?? false }

    func stop() {
        view.player?.pause()
        view.player = nil
        view.removeFromSuperview()
    }
}
