import ChatLooks
import ConversationFeature
import DesignSystem
import SwiftUI

@main
struct MatterMokaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(Preferences.theme) private var themeID = Theme.blue.id
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system

    @AppStorage(Preferences.showsSidebar) private var showsSidebar = true

    init() { AppModel.prepareSample() }

    var body: some Scene {
        Window("Matter Moka", id: "main") {
            MainWindow(model: delegate.model).environment(\.theme, .saved(themeID))
                .background(WindowPlace())
                .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.look }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(Size.window)
        // macOS would remember a closed window and start the app without one.
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New conversation…") { delegate.model.panel = .people }.keyboardShortcut("n").disabled(delegate.model.store == nil)
                Button("Jump to…") { delegate.model.panel = delegate.model.panel == .jump ? nil : .jump }.keyboardShortcut("k").disabled(delegate.model.store == nil)
                Divider()
                Button("Browse channels…") { delegate.model.panel = .channels }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(delegate.model.store == nil)
                Button("New channel…") { delegate.model.panel = .newChannel }.disabled(delegate.model.store == nil)
                Button("Threads") { delegate.model.store?.open(board: .threads) }.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(delegate.model.store == nil)
                Button("Search every channel") { delegate.model.store?.open(board: .found) }.keyboardShortcut("f", modifiers: [.command, .shift]).disabled(delegate.model.store == nil)
            }
            CommandGroup(replacing: .sidebar) {
                Button(showsSidebar ? "Hide sidebar" : "Show sidebar") { showsSidebar.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
                Divider()
                Button("Back") { delegate.model.store?.goBack() }.keyboardShortcut("[").disabled(delegate.model.store?.past.isEmpty ?? true)
                Button("Forward") { delegate.model.store?.goForward() }.keyboardShortcut("]").disabled(delegate.model.store?.future.isEmpty ?? true)
                Divider()
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { delegate.model.settings = .general }.keyboardShortcut(",").disabled(delegate.model.store == nil)
            }
        }
    }
}

/// Keeps where the window is and how large. SwiftUI would only do so together with opening no window
/// after it was closed.
private struct WindowPlace: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSView { Holder() }
    func updateNSView(_: NSView, context _: Context) {}

    private final class Holder: NSView {
        private var lights: WindowLights?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Deeper colours would double what every layer takes, and nothing here has them.
            window?.depthLimit = .twentyfourBitRGB
            lights = window.map(WindowLights.init)
            // Samples are measured at one size.
            guard let window, !CommandLine.arguments.contains("--sample") else { return }
            window.setFrameAutosaveName("main window")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSUserInterfaceValidations {
    let model = AppModel()
    private let notices = Notices()

    func applicationDidFinishLaunching(_: Notification) {
        notices.opened = { [weak self] in self?.model.show(channel: $0, thread: $1) }
        model.notify = { [weak self] in self?.notices.post($0) }
        model.signedOut = { [weak self] in self?.notices.removeAll() }
        model.start()
        // Also while the window is closed.
        Task { [model] in
            for await badge in Observations({ model.store?.badge }) { NSApp.dockTile.badgeLabel = badge }
        }
        afterDisplay { [weak self] in self?.makeSureOfAWindow() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// Give SwiftUI its first display pass. If it launched without a window,
    /// ask for one as soon as that pass finishes.
    private func makeSureOfAWindow() {
        guard !NSApp.isHidden, !NSApp.windows.contains(where: { $0.isVisible || $0.isMiniaturized }) else { return }
        try? Self.requestReopen()
    }

    /// Opening the bundle URL can redirect the request to a different running copy.
    static func requestReopen() throws {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                           targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        _ = try event.sendEvent(options: .noReply, timeout: 5)
    }

    func applicationDidBecomeActive(_: Notification) { model.setActive(true) }
    func applicationDidResignActive(_: Notification) { model.setActive(false) }
    /// Out of sight, pictures are only in the way. They are on this Mac and come back when they are drawn.
    func applicationDidChangeOcclusionState(_: Notification) {
        if !NSApp.occlusionState.contains(.visible) { model.store?.pictures.rest() }
    }
    func applicationWillTerminate(_: Notification) { model.prepareToQuit() }
    /// Closing the window leaves the app running, so that messages still arrive.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }

    /// Copying what is marked in a message, when nothing in front of this takes it.
    @objc func copy(_: Any?) { WordSelection.copy() }
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool { item.action != #selector(copy(_:)) || WordSelection.words != nil }

    @objc private func woke() { model.reconnect() }
}
