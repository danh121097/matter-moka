import ChatCore
import ConversationFeature
import ChatLooks
import DesignSystem
import FindingFeature
import PlacesFeature
import SettingsFeature
import SignInFeature
import SwiftUI

struct MainWindow: View {
    let model: AppModel

    var body: some View {
        ZStack {
            // Its edge around the panes holds the window too.
            Backdrop().windowGrip()
            switch model.screen {
            case .starting: Color.clear
            case .signIn(let server, let login, let reason): SignInScreen(server: server, login: login, reason: reason, done: model.finishSignIn).id(reason)
            case .chat(let store): ChatScreen(store: store, model: model)
            }
        }
        .frame(minWidth: Size.smallestWindow.width, minHeight: Size.smallestWindow.height)
        .ignoresSafeArea()
        .asks(.init { model.problem } set: { model.problem = $0 }) { Question("Something went wrong", $0, symbol: "exclamationmark.triangle") }
    }
}

/// The channels, the open one, and its open thread.
struct ChatScreen: View {
    @Bindable var store: ChatStore
    @Bindable var model: AppModel
    @AppStorage("lastChannel") private var lastChannel = ""
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system
    @AppStorage(Preferences.sidebarWidth) private var sidebarWidth = Double(Size.sidebar)
    @AppStorage(Preferences.threadWidth) private var threadWidth = Double(Size.thread)
    @State private var isSigningOut = false
    /// The thread is in its place, and not out of sight beside the window.
    @State private var isThreadIn = false
    @State private var isSidebarIn = UserDefaults.standard.object(forKey: Preferences.showsSidebar) as? Bool ?? true
    @AppStorage(Preferences.showsSidebar) private var showsSidebar = true
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in screen(width: space.size.width) }
    }

    private func screen(width: CGFloat) -> some View {
        // The channel keeps room to read in, however wide the others were in a larger window.
        let free = width - 4 * Size.paneGap - Size.smallestChannel
        let mostSidebar = min(420, max(Size.sidebar, free - (isThreadIn ? Size.thread : 0)))
        let sidebar = min(max(sidebarWidth, Size.sidebar), mostSidebar)
        let mostThread = min(720, max(Size.thread, free - (isSidebarIn ? sidebar : 0)))
        let thread = min(max(threadWidth, Size.thread), mostThread)
        let left = isSidebarIn ? sidebar + Size.paneGap : 0, right = isThreadIn ? thread + Size.paneGap : 0
        return Sliding(x: left) { main }
            .environment(\.paneWidth, width - 2 * Size.paneGap - left - right)
            .environment(\.leadingRoom, isSidebarIn ? 0 : 70)
            .padding(.leading, left)
            .padding(.trailing, right)
            .overlay(alignment: .trailing) { ThreadPane(store: store, model: model, width: thread, isThreadIn: $isThreadIn) }
            .overlay(alignment: .leading) { sidebarPane(width: sidebar) }
            .overlay(alignment: .leading) {
                if isSidebarIn { PaneHandle(width: $sidebarWidth, first: Size.sidebar, range: Size.sidebar...mostSidebar).offset(x: sidebar) }
            }
            .overlay(alignment: .trailing) {
                if isThreadIn { PaneHandle(width: $threadWidth, first: Size.thread, range: Size.thread...mostThread, isFar: true).offset(x: -thread) }
            }
            .padding(Size.paneGap)
            .environment(\.isCovered, model.panel != nil || store.members != nil)
        .overlay {
            ZStack {
                switch model.panel {
                case .jump: JumpPanel(store: store, commands: commands) { model.panel = nil }.transition(panelMoves)
                case .people: PeoplePanel(store: store) { model.panel = nil }.transition(panelMoves)
                case .channels: ChannelsPanel(store: store, create: { model.panel = .newChannel }) { model.panel = nil }.transition(panelMoves)
                case .newChannel: NewChannelPanel(store: store) { model.panel = nil }.transition(panelMoves)
                case nil: if let members = store.members { MembersPanel(store: store, members: members, close: store.hideMembers).transition(panelMoves) }
                }
            }
            .environment(\.besideMessages, EdgeInsets(top: 0, leading: left, bottom: 0, trailing: right))
            .moves(Movement.morph, value: model.panel)
            .moves(Movement.morph, value: store.members?.channelID)
        }
        .overlay(alignment: .top) { notice }
        .onChange(of: store.hasSidebar, initial: true) { openLastChannel() }
        .onChange(of: store.team) { openLastChannel() }
        .onChange(of: showsSidebar) { moveSidebar() }
        .onChange(of: store.channel?.id) {
            if let id = store.channel?.id { lastChannel = id }
        }
        .onChange(of: store.visits) { model.settings = nil }
        .sheet(isPresented: .init { store.form != nil } set: { if !$0 { store.closeForm() } }) {
            if let form = store.form { BotFormSheet(store: store, form: form).id(form.number).environment(\.theme, theme) }
        }
        .asks($isSigningOut) {
            Question("Sign out of \(store.account.host)?", "Messages, unsent messages and pictures are removed from this Mac. Everything on the server stays.",
                     symbol: "rectangle.portrait.and.arrow.right", action: "Sign out") { store.signOut() }
        }
    }

    @ViewBuilder private var main: some View {
        if model.settings != nil {
            SettingsPage(store: store, tab: $model.settings, signOut: { isSigningOut = true })
        } else {
            channel
        }
    }

    /// What ⌘K can do besides going somewhere.
    private var commands: [JumpCommand] {
        [
            JumpCommand("New conversation", symbol: "square.and.pencil") { model.panel = .people },
            JumpCommand("Threads", symbol: "bubble.left.and.bubble.right") { store.open(board: .threads) },
            JumpCommand("Saved messages", symbol: "bookmark") { store.open(board: .saved) },
            JumpCommand("Browse channels", symbol: "number") { model.panel = .channels },
            JumpCommand("New channel", symbol: "plus.bubble") { model.panel = .newChannel },
            JumpCommand("Settings", symbol: "gearshape") { model.settings = .general },
            JumpCommand("Profile", symbol: "person.crop.circle") { model.settings = .profile },
            JumpCommand("Password and security", symbol: "lock") { model.settings = .security },
            JumpCommand(showsSidebar ? "Hide the sidebar" : "Show the sidebar", symbol: "sidebar.left") { showsSidebar.toggle() },
            JumpCommand("Set yourself as online", symbol: "circle.fill") { store.setPresence(.online) },
            JumpCommand("Set yourself as away", symbol: "moon") { store.setPresence(.away) },
            JumpCommand("Do not disturb", symbol: "bell.slash") { store.setPresence(.busy) },
            JumpCommand("Mark this conversation as unread", symbol: "envelope.badge") { if let id = store.channel?.id { store.markUnread(id) } },
            JumpCommand("Light mode", symbol: "sun.max") { appearance = .light },
            JumpCommand("Dark mode", symbol: "moon.stars") { appearance = .dark },
            JumpCommand("Sign out", symbol: "rectangle.portrait.and.arrow.right") { isSigningOut = true }
        ]
    }

    @ViewBuilder private var channel: some View {
        if let board = store.board {
            BoardPage(store: store, board: board).id(board.page)
        } else if let channel = store.channel {
            ConversationPane(store: store, conversation: channel, channel: store.row(of: channel.id)).id(channel.id)
        } else {
            HomePane(store: store, jump: { model.panel = .jump }, write: { model.panel = .people }, openSettings: { model.settings = .general })
        }
    }

    private var panelMoves: AnyTransition { .scale(scale: 0.97, anchor: .top).combined(with: .opacity) }

    private func sidebarPane(width: CGFloat) -> some View {
        Sliding(offset: isSidebarIn ? 0 : -(width + 2 * Size.paneGap)) {
            Sidebar(store: store, jump: { model.panel = .jump }, write: { model.panel = .people }, browse: { model.panel = .channels }, create: { model.panel = .newChannel },
                    openSettings: { model.settings = $0 == .profile ? .profile : .general }, signOut: { isSigningOut = true })
        }
        .frame(width: width)
        .accessibilityHidden(!isSidebarIn)
    }

    private func moveSidebar() { Slide.run(isStill: reduceMotion) { isSidebarIn = showsSidebar } }

    /// Where the person was, or the first channel there is.
    private func openLastChannel() {
        guard store.hasSidebar, store.channel == nil, store.board == nil else { return }
        if let id = store.row(of: lastChannel)?.id ?? store.sections.lazy.compactMap(\.channels.first).first?.id { store.open(channel: id) }
    }

    @ViewBuilder private var notice: some View {
        ZStack {
            if let told = store.told {
                Text(told).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .floats(corner: 20)
                    .padding(.top, 18)
                    .transition(.offset(y: -20).combined(with: .opacity))
                    .task(id: told) {
                        AccessibilityNotification.Announcement(told).post()
                        try? await Task.sleep(for: .seconds(5))
                        if !Task.isCancelled { store.told = nil }
                    }
            }
        }
        .moves(Movement.morph, value: store.told)
    }
}

/// Only the pane itself observes the thread being prepared or removed.
/// The other panes need to update when the space it takes changes.
private struct ThreadPane: View {
    let store: ChatStore
    let model: AppModel
    let width: CGFloat
    @Binding var isThreadIn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The thread on screen. It is there before it slides in, and until it has slid out.
    @State private var shownThread: ConversationStore?
    /// Counts what the thread was asked to do, so that only the last has a say.
    @State private var threadTurn = 0

    private var wantsThread: Bool { store.thread != nil && model.settings == nil }

    var body: some View {
        ZStack {
            if let thread = shownThread {
                ThreadContent(store: store, thread: thread, width: width, isThreadIn: isThreadIn)
            }
        }
        .onChange(of: wantsThread ? store.thread?.id : nil, initial: true) { moveThread() }
    }

    /// The pane is made out of sight first, with what this Mac has of the thread, and then slides in.
    private func moveThread() {
        let isOpening = wantsThread
        threadTurn += 1
        let turn = threadTurn
        if isOpening { shownThread = store.thread }
        guard isThreadIn != isOpening else {
            // Closed before it began to move.
            if !isOpening { shownThread = nil }
            return
        }
        Task {
            for wait in 0..<5 where wait == 0 || isOpening && shownThread?.isReady == false { try? await Task.sleep(for: .milliseconds(16)) }
            guard turn == threadTurn else { return }
            Slide.run(isStill: reduceMotion) { isThreadIn = isOpening } done: { _ in
                if turn == threadTurn, !isOpening { shownThread = nil }
            }
        }
    }
}

/// Changing the requested thread does not change what the moving pane displays
/// until its offset or its actual conversation changes.
private struct ThreadContent: View {
    let store: ChatStore
    let thread: ConversationStore
    let width: CGFloat
    let isThreadIn: Bool

    var body: some View {
        Sliding(offset: isThreadIn ? 0 : width + 2 * Size.paneGap) {
            ConversationPane(store: store, conversation: thread, channel: store.row(of: thread.channelID)).id(thread.id)
        }
        .frame(width: width)
        .environment(\.paneWidth, width)
    }
}
