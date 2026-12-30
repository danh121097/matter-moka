import AppKit
import ChatBridge
@testable import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI
import Testing
@testable import ConversationFeature
@testable import FindingFeature
@testable import MatterMoka
@testable import PlacesFeature
import SettingsFeature
@testable import SignInFeature

/// Draws the screens into files, to look at them: `PICTURES=<folder> swift test --filter Pictures`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PICTURES"] != nil), .serialized)
struct PicturesTests {
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["PICTURES"] ?? "/dev/null")

    @Test(arguments: [false, true]) func screens(isDark: Bool) async throws {
        let store = ChatStore.sample(messages: 60)
        let model = AppModel()
        await EmojiCatalog.shared.load()
        store.open(thread: store.channel!.rows.last!.id)
        try await draw("chat", ChatScreen(store: store, model: model), isDark)
        store.closeThread()
        store.open(channel: "dm-lena")
        store.fill(messages: 20)
        try await draw("link", ChatScreen(store: store, model: model), isDark)
        store.channel?.draft = "Hỏi @li"
        try await draw("direct", ChatScreen(store: store, model: model), isDark)
        try await draw("emoji", EmojiPicker(store: store) { _, _ in }.padding(20), isDark, size: CGSize(width: 400, height: 470))
    }

    /// Each step, with a server that is made up.
    @Test(arguments: [false, true]) func signIn(isDark: Bool) async throws {
        try await draw("sign-in", SignInScreen(server: "", reason: nil) { _ in }, isDark)
        let form = SignInForm(address: "", reason: nil) { _ in }
        form.show(ServerInfo(url: "https://chat.example.com", host: "chat.example.com", name: "North Studio", version: "10.6.0", takesPassword: true, resetPage: "https://chat.example.com/reset"))
        (form.login, form.password) = ("an@example.com", "made up")
        try await draw("sign-in-password", SignInScreen(form: form), isDark)
        try await draw("sign-in-small", SignInScreen(server: "chat", reason: "That does not look like a server address.") { _ in }, isDark, size: Size.smallestWindow)
    }

    @Test(arguments: [false, true]) func panels(isDark: Bool) async throws {
        let store = ChatStore.sample(messages: 60), model = AppModel()
        store.open(thread: store.channel!.rows.last!.id)
        store.fillThread()
        try await draw("thread", ChatScreen(store: store, model: model), isDark)
        store.closeThread()
        model.panel = .jump
        try await draw("jump", ChatScreen(store: store, model: model), isDark)
        try await draw("jump-found", JumpPanel(store: store, commands: [JumpCommand("Dark mode", symbol: "moon.stars") {}], words: "m") {}, isDark)
        model.panel = .people
        try await draw("people", ChatScreen(store: store, model: model), isDark)
        model.panel = nil
        store.channel?.edit(store.channel!.rows.last { $0.isMine && $0.kind == .message }!)
        try await draw("editing", ChatScreen(store: store, model: model), isDark)
        store.channel?.endEditing()
        for tab in [SettingsTab.profile, .security] {
            model.settings = tab
            try await draw("settings-\(tab.rawValue)", ChatScreen(store: store, model: model), isDark, size: CGSize(width: 1280, height: 900))
        }
        model.settings = .general
        try await draw("settings-tall", ChatScreen(store: store, model: model), isDark, size: CGSize(width: 1100, height: 1500))
        try await draw("settings", ChatScreen(store: store, model: model), isDark, size: CGSize(width: 1280, height: 1000))
        store.setStatus(StatusRow(emoji: "coffee", glyph: "☕️", picture: nil, text: "Coffee break", until: nil))
        try await draw("person-menu", PersonMenu(store: store, openSettings: { _ in }, signOut: {}), isDark, size: CGSize(width: 330, height: 460))
        try await draw("person-card", PersonCard(store: store, person: store.people["lena"]!), isDark, size: CGSize(width: 370, height: 320))
    }

    /// Files that play, open and are on their way, somebody who writes, and the menu of a message.
    @Test(arguments: [false, true]) func files(isDark: Bool) async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "plan.pdf")
        let page = NSTextView(frame: CGRect(x: 0, y: 0, width: 595, height: 842))
        page.string = "Launch plan\n\n1. Freeze the features\n2. Test on macOS 26\n3. Write the release notes"
        page.font = .systemFont(ofSize: 26)
        try page.dataWithPDF(inside: page.bounds).write(to: place)
        let photo = FileManager.default.temporaryDirectory.appending(path: "night.png")
        let logo = ImageRenderer(content: Logo(size: 600))
        try NSBitmapImageRep(cgImage: #require(logo.cgImage)).representation(using: .png, properties: [:])?.write(to: photo)
        let store = ChatStore.sample(messages: 3)
        store.open(channel: "dm-lena")
        store.fill(messages: 5)
        var rows = store.channel!.rows.filter { $0.kind == .message }
        func file(_ name: String, _ kind: FileKind, _ url: URL? = nil, wide: Int32 = 0, high: Int32 = 0) -> FileRow {
            FileRow(id: url.map { "local:\($0.path)" } ?? name, name: name, size: 852_000, kind: kind, width: wide, height: high)
        }
        let all = [file("plan.pdf", .pages, place), file("Screen Recording.mov", .film), file("Demo.mp3", .sound), file("api.json", .other), file("night.png", .image, photo, wide: 600, high: 600)]
        for (index, file) in all.enumerated() {
            (rows[index].files, rows[index].link, rows[index].replies, rows[index].reactions) = ([file], nil, nil, [])
            (rows[index].blocks, rows[index].isMine) = (index == 3 ? rows[index].blocks : [], index > 2)
        }
        for index in [3, 4] { rows[index].state = .sending }
        let changes = ListChanges(removed: [], inserted: rows.enumerated().map { PlacedRow(index: UInt32($0.offset), row: $0.element) }, updated: [], count: 5, startsOver: true)
        store.take([.event(.messages(place: "dm-lena", changes: changes)), .event(.typing(place: "dm-lena", names: ["Lena Hart"]))])
        let model = AppModel()
        Task { for share in [0.2, 0.42] { try? await Task.sleep(for: .milliseconds(300)); store.take([3, 4].map { .event(.sending(place: "dm-lena", key: rows[$0].key, share: share)) }) } }
        try await draw("files", ChatScreen(store: store, model: model), isDark, size: CGSize(width: 1100, height: 1080))
        try await draw("menu", ActionMenu(store.menu(for: store.sections[1].channels[1]) {}) {}, isDark, size: CGSize(width: 280, height: 260))
    }

    @Test func wide() async throws {
        let store = ChatStore.sample(messages: 40), settings = UserDefaults.standard
        defer { [Preferences.threadWidth, Preferences.sidebarWidth].forEach(settings.removeObject) }
        settings.set(460, forKey: Preferences.threadWidth)
        settings.set(300, forKey: Preferences.sidebarWidth)
        store.open(channel: "dm-lena")
        store.fill(messages: 40)
        store.open(thread: "a")
        store.fillThread()
        let photo = ImageRenderer(content: Logo(size: 60))
        store.pictures.take([.init(.emoji, "e1", bytes: try NSBitmapImageRep(cgImage: #require(photo.cgImage)).representation(using: .png, properties: [:]))])
        var row = store.channel!.rows.last { $0.kind == .message }!
        row.reactions = [EmojiReaction(name: "bufo", glyph: "", emoji: "e1", count: 7, isMine: true, people: []), EmojiReaction(name: "frog", glyph: "🐸", emoji: nil, count: 4, isMine: false, people: []), EmojiReaction(name: "heart", glyph: "❤️", emoji: nil, count: 12, isMine: false, people: [])]
        let count = UInt32(store.channel!.rows.count)
        store.take([.event(.messages(place: "dm-lena", changes: ListChanges(removed: [], inserted: [], updated: [PlacedRow(index: count - 1, row: row)], count: count, startsOver: false)))])
        try await draw("wide", ChatScreen(store: store, model: AppModel()), true, size: CGSize(width: 1400, height: 850))
        try await draw("smallest", ChatScreen(store: store, model: AppModel()), true, size: Size.smallestWindow)
    }

    @Test(arguments: [false, true]) func bubbles(isDark: Bool) async throws {
        let store = ChatStore.sample(messages: 40), settings = UserDefaults.standard
        defer { [Preferences.messageLook, Preferences.wallpaper].forEach(settings.removeObject) }
        settings.set(MessageLook.bubbles.rawValue, forKey: Preferences.messageLook)
        store.open(channel: "dm-lena")
        store.fill(messages: 40)
        try await draw("bubbles", ChatScreen(store: store, model: AppModel()), isDark)
        let model = AppModel()
        model.settings = .general
        try await draw("bubble-settings", ChatScreen(store: store, model: model), isDark, size: CGSize(width: 1100, height: 900))
    }

    @Test func looks() async throws {
        let store = ChatStore.sample(messages: 20)
        store.open(channel: "dm-lena")
        store.fill(messages: 20)
        for id in ["aurora", "dracula", "sunset", ThemeRecipe(accent: 0xFFD400, glow: 0xFF2E7E, ground: 0x200020).id] {
            try await draw("look-\(id.prefix(6))", ChatScreen(store: store, model: AppModel()), true, size: CGSize(width: 900, height: 600), theme: .saved(id))
        }
    }

    @Test func sidebar() async throws {
        let store = ChatStore.sample(messages: 30), model = AppModel(), settings = UserDefaults.standard
        defer { ["placeFilter", Preferences.showsSidebar].forEach(settings.removeObject) }
        settings.set("chats", forKey: "placeFilter")
        try await draw("chats", ChatScreen(store: store, model: model), true)
        settings.set(false, forKey: Preferences.showsSidebar)
        try await draw("no-sidebar", ChatScreen(store: store, model: model), false)
    }

    @Test(arguments: [false, true]) func manyChannels(isDark: Bool) async throws {
        let store = ChatStore.sample(messages: 60), model = AppModel()
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        store.open(board: .threads)
        let threads = (0..<4).map { n in
            ThreadRow(id: "t\(n)", channelId: "general", place: ["general", "ios-app", "Lena Hart", "random"][n], authorId: ["lena", "marco", "ben", "hugo"][n], author: ["Lena Hart", "Marco Rossi", "Ben Walker", "Hugo Martin"][n],
                      first: ["Please look at the new design, it has to be settled today so that the customer gets it in time.", "The new build opens slowly", "What is for lunch?", "Who has time for a review?"][n], lastAuthor: "Nina Patel", last: "Ok, let me see", replies: 5, unread: n < 2 ? 2 : 0, mentions: n == 0 ? 1 : 0, lastMs: now - Int64(n) * 5_400_000, people: ["lena", "marco", "nina"])
        }
        store.take([.event(.threads(threads: threads, isWhole: true, hasAnswered: true))])
        store.open(thread: "t0", in: "general")
        store.fillThread()
        try await draw("threads", ChatScreen(store: store, model: model), isDark)
        store.open(board: .saved)
        func span(_ text: String) -> TextBlock { TextBlock(kind: .paragraph, quote: 0, indent: 0, spans: [Span(text: text, bold: false, italic: false, strike: false, code: false, link: nil, mention: false, isMe: false, emoji: nil)]) }
        func option(_ title: String, _ value: String) -> BotOption { BotOption(title: title, value: value) }
        func action(_ title: String, isMenu: Bool = false, isMain: Bool = false, isRed: Bool = false) -> BotAction { BotAction(id: title, title: title, isMenu: isMenu, source: "", options: [], chosen: "", isMain: isMain, isRed: isRed, isDisabled: false, cookie: "") }
        var rows = sampleRows(count: 40).filter { $0.kind == .message }.suffix(3).map { $0 }
        for index in rows.indices { (rows[index].channelId, rows[index].place, rows[index].startsGroup) = ("general", "general", true) }
        (rows[2].blocks, rows[2].isBot, rows[2].files, rows[2].link) = ([span("Deploy 1.2 to the test server?")], true, [], nil)
        rows[2].cards = [BotCard(color: "2eb67d", blocks: [span("Branch: main · 14 changes · every check passed")], actions: [action("Deploy", isMain: true), action("Choose a server", isMenu: true), action("Cancel", isRed: true)])]
        store.take([.event(.shelf(channelId: "", kind: .saved, words: "", rows: rows))])
        try await draw("saved", ChatScreen(store: store, model: model), isDark)
        store.open(channel: "general")
        store.fill(messages: 30)
        model.panel = .channels
        store.take([.event(.channels(channels: [
            OpenChannel(id: "a", name: "Reading", purpose: "One book a month", people: 24, isJoined: false, lastMs: 0), OpenChannel(id: "general", name: "general", purpose: "", people: 86, isJoined: true, lastMs: 0), OpenChannel(id: "c", name: "Design", purpose: "Thoughts on new screens", people: 12, isJoined: false, lastMs: 0)
        ]))])
        try await draw("channels", ChatScreen(store: store, model: model), isDark)
        model.panel = .newChannel
        try await draw("new-channel", ChatScreen(store: store, model: model), isDark)
        model.panel = nil
        store.showMembers(of: "general")
        store.take([.event(.members(channelId: "general", people: store.everybodyKnown, admins: ["lena"])), .event(.outsiders(channelId: "general", people: []))])
        try await draw("members", ChatScreen(store: store, model: model), isDark)
        func field(_ name: String, _ kind: FieldKind, _ value: String = "") -> FormField { FormField(name: name, title: name, hint: kind == .switch ? "Tell the whole team" : "", help: "", kind: kind, source: "", options: [option("Holiday", "a")], value: value, isOptional: kind == .lines, isNumber: false) }
        try await draw("form", BotFormSheet(store: store, form: BotForm(number: 1, url: "", callback: "", state: "", title: "Time off", about: "This goes to your manager.", fields: [field("Day", .line, "12/01"), field("Kind", .menu, "a"), field("Reason", .lines), field("Tell", .switch, "true")], action: "Send", tellsCancel: false)), isDark, size: CGSize(width: 520, height: 560))
    }

    private func draw(_ name: String, _ view: some View, _ isDark: Bool, size: CGSize = Size.window, theme: Theme = .blue) async throws {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: ZStack { Backdrop(); view }.environment(\.theme, theme))
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(1200))
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(isDark ? "dark" : "light").png"))
    }
}
