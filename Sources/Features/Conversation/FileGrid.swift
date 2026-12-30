import AppKit
import ChatCore
import DesignSystem
import SwiftUI

/// Files as tiles or as lines. Only those in sight exist, and they are used again as the page
/// scrolls: as SwiftUI views they stayed, with their pictures, also after the page was gone.
struct FileGrid: NSViewRepresentable {
    let store: ChatStore
    let files: [SharedFile]
    let isList: Bool
    let open: (SharedFile) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isCovered) private var isCovered

    func makeCoordinator() -> FileGridController { FileGridController(store: store) }
    func makeNSView(context: Context) -> NSScrollView { context.coordinator.scroll }

    func updateNSView(_: NSScrollView, context: Context) {
        context.coordinator.open = open
        context.coordinator.isCovered = isCovered
        context.coordinator.show(files, isList: isList, look: FileLook(theme: theme, isDark: scheme == .dark))
    }

    static func dismantleNSView(_: NSScrollView, coordinator: FileGridController) { coordinator.end() }
}

struct FileLook: Equatable {
    let theme: Theme
    let isDark: Bool

    func color(_ role: Theme.Role) -> NSColor { theme.shade(role, isDark: isDark).color }
    static func == (one: Self, other: Self) -> Bool { one.theme == other.theme && one.isDark == other.isDark }
}

@MainActor
final class FileGridController: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    private static let gap: CGFloat = 12
    let scroll = FloatingScrollView()
    let grid = NSCollectionView()
    var open: (SharedFile) -> Void = { _ in }
    var isCovered = false {
        didSet { if isCovered != oldValue { grid.visibleItems().forEach { ($0.view as? FileTile)?.isCovered = isCovered } } }
    }
    private let store: ChatStore
    private var files: [SharedFile] = []
    private var isList = false
    private var look: FileLook?
    private var width: CGFloat = 0

    init(store: ChatStore) {
        self.store = store
        super.init()
        let layout = NSCollectionViewFlowLayout()
        grid.collectionViewLayout = layout
        grid.backgroundColors = [.clear]
        grid.register(FileItem.self, forItemWithIdentifier: FileItem.id)
        (grid.dataSource, grid.delegate) = (self, self)
        scroll.documentView = grid
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: scroll)
    }

    func show(_ files: [SharedFile], isList: Bool, look: FileLook) {
        guard files != self.files || isList != self.isList || look != self.look else { return }
        (self.files, self.isList, self.look) = (files, isList, look)
        grid.reloadData()
    }

    func end() {
        files = []
        grid.reloadData()
        (grid.dataSource, grid.delegate) = (nil, nil)
    }

    @objc private func resized() {
        guard scroll.frame.width != width else { return }
        width = scroll.frame.width
        grid.collectionViewLayout?.invalidateLayout()
    }

    func collectionView(_: NSCollectionView, numberOfItemsInSection _: Int) -> Int { files.count }

    func collectionView(_ grid: NSCollectionView, itemForRepresentedObjectAt place: IndexPath) -> NSCollectionViewItem {
        let item = grid.makeItem(withIdentifier: FileItem.id, for: place), file = files[place.item]
        if let tile = item.view as? FileTile, let look {
            tile.isCovered = isCovered
            tile.show(file, isLine: isList, look: look, pictures: store.pictures.small) { [weak self] in self?.open(file) }
        }
        return item
    }

    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, sizeForItemAt _: IndexPath) -> NSSize {
        // As the edges below, and a little for what rounding adds.
        let room = scroll.frame.width - (isList ? 24 : 32) - 1
        guard !isList else { return NSSize(width: max(100, room), height: 60) }
        let columns = max(1, floor((room + Self.gap) / (160 + Self.gap)))
        return NSSize(width: max(100, floor((room - (columns - 1) * Self.gap) / columns)), height: 170)
    }

    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, insetForSectionAt _: Int) -> NSEdgeInsets {
        isList ? NSEdgeInsets(top: 0, left: 12, bottom: 12, right: 12) : NSEdgeInsets(top: 0, left: 16, bottom: 16, right: 16)
    }

    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumLineSpacingForSectionAt _: Int) -> CGFloat { isList ? 2 : Self.gap }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumInteritemSpacingForSectionAt _: Int) -> CGFloat { isList ? 0 : Self.gap }
}

private final class FileItem: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("file")

    override func loadView() { view = FileTile(frame: .zero) }

    override func prepareForReuse() {
        super.prepareForReuse()
        (view as? FileTile)?.forget()
    }
}

/// One file: what is in it, its name, and who sent it when.
final class FileTile: NSView {
    /// Of the picture, in pixels. The same for every width, so that a picture is made once.
    private static let tilePixels = CGSize(width: 440, height: 320), linePixels = CGSize(width: 88, height: 88)
    private let picture = CALayer(), sign = NSImageView()
    private var light: SkeletonLayer?
    private var shared: SharedFile?
    private var look: FileLook?
    private var isLine = false
    private var click: () -> Void = {}
    private var waiting: Task<Void, Never>?
    /// A panel stands over the files.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            isHovered = false
            window?.invalidateCursorRects(for: self)
        }
    }
    private var isHovered = false { didSet { if isHovered != oldValue { paint() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        picture.masksToBounds = true
        picture.cornerCurve = .continuous
        picture.contentsGravity = .resize
        layer?.addSublayer(picture)
        addSubview(sign)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func forget() {
        waiting?.cancel()
        (shared, isHovered, click, toolTip) = (nil, false, {}, nil)
        put(nil)
    }

    func show(_ shared: SharedFile, isLine: Bool, look: FileLook, pictures: SmallPictures, click: @escaping () -> Void) {
        waiting?.cancel()
        (self.shared, self.isLine, self.look, self.click) = (shared, isLine, look, click)
        toolTip = shared.file.name
        layer?.cornerRadius = isLine ? 14 : 15
        layer?.borderWidth = isLine ? 0 : 1
        picture.cornerRadius = isLine ? 11 : 0
        sign.image = NSImage(systemSymbolName: shared.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: isLine ? 17 : 28, weight: .medium))
        sign.contentTintColor = look.color(.mark)
        put(nil)
        paint()
        needsLayout = true
        needsDisplay = true
        let isImage = shared.file.kind == .image, size = isLine ? Self.linePixels : Self.tilePixels
        // Small documents show their first page. Larger ones would be fetched whole just to pass by.
        guard let id = isImage ? shared.file.id : shared.file.size < 3 << 20 ? shared.file.previewID : nil else { sign.isHidden = false; return }
        if let here = pictures.here(id, size) { return put(here) }
        waiting = Task { [weak self] in
            // Most are on this Mac, and a skeleton would only flash.
            let slow = Task { try? await Task.sleep(for: .milliseconds(180)); if !Task.isCancelled { self?.wait() } }
            let new = await pictures.get(id, size, fromTop: !isImage)
            slow.cancel()
            guard !Task.isCancelled, let self else { return }
            put(new, fades: true)
            sign.isHidden = new != nil
        }
    }

    private func put(_ new: CGImage?, fades: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light?.removeFromSuperlayer()
        light = nil
        sign.isHidden = true
        picture.contents = new
        if fades, new != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CATransition()
            fade.duration = 0.18
            picture.add(fade, forKey: "fade")
        }
        CATransaction.commit()
    }

    private func wait() {
        guard light == nil, picture.contents == nil, let look, picture.bounds.width > 0 else { return }
        let new = SkeletonLayer(frame: picture.frame, corner: picture.cornerRadius, isDark: look.isDark)
        layer?.addSublayer(new)
        light = new
    }

    private func paint() {
        guard let look else { return }
        layer?.backgroundColor = isLine && !isHovered ? nil : look.color(isLine ? .hover : isHovered ? .selected : .raised).cgColor
        layer?.borderColor = look.color(.line).cgColor
        picture.backgroundColor = look.color(isLine ? .raised : .wash).cgColor
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = isLine ? CGRect(x: 8, y: 8, width: 44, height: 44) : CGRect(x: 0, y: 0, width: bounds.width, height: 118)
        light?.frame = picture.frame
        picture.contentsRect = part
        CATransaction.commit()
        sign.frame = picture.frame
    }

    /// The whole width of the picture, and as much of its height as there is room for: the top of a
    /// page, the middle of a photo.
    private var part: CGRect {
        guard !isLine, picture.bounds.width > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let share = picture.bounds.height / picture.bounds.width * Self.tilePixels.width / Self.tilePixels.height
        guard share < 1 else { return CGRect(x: (1 - 1 / share) / 2, y: 0, width: 1 / share, height: 1) }
        return CGRect(x: 0, y: shared?.file.kind == .image ? (1 - share) / 2 : 1 - share, width: 1, height: share)
    }

    override func setFrameSize(_ size: NSSize) {
        if size.width != frame.width { needsDisplay = true }
        super.setFrameSize(size)
    }

    override func draw(_: NSRect) {
        guard let shared, let look else { return }
        let left: CGFloat = isLine ? 64 : 10, top: CGFloat = isLine ? 13 : 127, room = bounds.width - left - 10
        func line(_ words: String, _ font: NSFont, _ role: Theme.Role, _ y: CGFloat, _ cut: NSLineBreakMode) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = cut
            (words as NSString).draw(with: CGRect(x: left, y: y, width: room, height: 17), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: font, .foregroundColor: look.color(role), .paragraphStyle: style])
        }
        line(shared.file.name, .systemFont(ofSize: 13, weight: .semibold), .text, top, .byTruncatingMiddle)
        line(shared.about, .systemFont(ofSize: 11.5), .secondary, top + 18, .byTruncatingTail)
    }

    // MARK: The pointer, and people who hear

    override func mouseEntered(with _: NSEvent) { isHovered = !isCovered }
    override func mouseExited(with _: NSEvent) { isHovered = false }
    override func mouseDown(with _: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { click() } }
    override func resetCursorRects() { if !isCovered { addCursorRect(bounds, cursor: .pointingHand) } }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { shared.map { "\($0.file.name), \($0.about)" } }
    override func accessibilityPerformPress() -> Bool { click(); return true }
}
