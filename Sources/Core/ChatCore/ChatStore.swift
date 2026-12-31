import ChatBridge
import Foundation
import Observation

/// An account that is open: what the window shows of it, and what the person does.
@MainActor @Observable
public final class ChatStore {
    public struct Notice: Equatable, Sendable {
        public let title: String, body: String, channelID: String, rootID: String, postID: String
        public let sound: String?
    }

    public let account: AccountInfo
    public private(set) var me: Person
    public private(set) var settings = OwnSettings()
    /// The settings came from the server, so they can be changed.
    public private(set) var hasSettings = false
    public private(set) var teams: [Team] = []
    /// What stands beside the conversation of the open channel.
    public private(set) var shelf: ChannelShelf?
    public private(set) var team = ""
    public private(set) var sections: [ChannelSection] = []
    /// `sections` has come, so an empty one is empty and not on its way.
    public private(set) var hasSidebar = false
    public private(set) var people: [String: Person] = [:]
    public private(set) var presences: [String: Presence] = [:]
    /// When those who are not here were last, in milliseconds.
    public private(set) var lastSeen: [String: Int64] = [:]
    public private(set) var link = ConnectionLink.connecting
    public private(set) var channel: ConversationStore?
    public private(set) var thread: ConversationStore?
    /// The server's own emoji.
    public private(set) var emoji: [EmojiChoice] = []
    /// Something that went wrong, for a moment.
    public var told: String?
    public let pictures = Pictures()
    public let mine: AccountStore
    public let files = FetchedFiles()
    @ObservationIgnored private lazy var previews = FilePreviews(files: files) { [weak self] in self?.pictures.take([$0]) }
    /// Who is writing, by channel or thread.
    public private(set) var typing: [String: [String]] = [:]
    /// Everybody one can write to, while somebody is being chosen.
    public private(set) var directory: [Person]?
    /// What a message said before, for the page that shows it.
    public private(set) var versions: (postID: String, all: [Version])?
    public private(set) var versionsFailed: String?
    @ObservationIgnored private var versionsPostID: String?
    /// Goes up whenever the person asks for a place, also for the one they are at.
    public private(set) var visits = 0
    @ObservationIgnored private var isChoosingPeople = false
    /// What stands in the place of a conversation.
    public private(set) var board: BoardStore?
    /// The channels of the team, while somebody looks for one; `nil` until the server has answered.
    public private(set) var openChannels: [OpenChannel]?
    public private(set) var openChannelsFailed: String?
    /// The channel whose people are shown.
    public private(set) var members: MembersStore?
    /// The messages the person saved.
    public private(set) var saved: Set<String> = []
    /// What a bot asks the person to fill in, and what it did not like about the last answer.
    public private(set) var form: BotForm?
    public private(set) var formProblem: (whole: String, fields: [String: String])?
    public private(set) var isSendingForm = false

    @ObservationIgnored public var notify: (Notice) -> Void = { _ in }
    /// The session is over; `true` when the server ended it.
    @ObservationIgnored public var ended: (Bool) -> Void = { _ in }
    @ObservationIgnored private var workspace: Workspace?
    /// Places by when they were opened, the last one first.
    @ObservationIgnored private var opened: [String] = []
    /// Where the arrows lead, the nearest last.
    public private(set) var past: [String] = []
    public private(set) var future: [String] = []
    @ObservationIgnored private var channels: [String: ChannelRow] = [:]
    /// Files attached in places that were left, for when the person comes back.
    @ObservationIgnored private let edits = KeptEdits()
    @ObservationIgnored private var attached: [String: [URL]] = [:]

    /// Shows what this Mac has of the account at once, and connects. `folder` is for tests.
    public init(account text: String, folder: String = "") throws(SignIn.Refusal) {
        guard let info = SignIn.info(of: text) else { throw SignIn.Refusal(message: "The saved session could not be read. Sign in again.") }
        account = info
        me = Person(id: "", username: info.username, name: info.name, position: "", picture: 0, isBot: false, status: nil, fullName: "", nickname: "", email: "", timeZone: "", rank: .member)
        mine = AccountStore()
        let ear = Ear(Mailbox { [weak self] in self?.take($0) }, forTiles: pictures.forTiles)
        do {
            workspace = try Workspace.open(account: text, folder: folder, listener: ear)
        } catch BridgeError.Told(let message) {
            throw SignIn.Refusal(message: message)
        } catch {
            throw SignIn.Refusal(message: "The account could not be opened. Quit the app and open it again.")
        }
        mine.use(workspace)
        files.workspace = workspace
        pictures.ask = { [weak self] kind, id in self?.load(kind, id) }
    }

    /// Without a server: for looking at the app, measuring it and testing it.
    init(sample: [CoreEvent]) {
        account = AccountInfo(key: "sample", host: "chat.example.com", username: "alex", name: "Alex Morgan")
        me = Person(id: "alex", username: "alex", name: "Alex Morgan", position: "", picture: 0, isBot: false, status: nil, fullName: "", nickname: "", email: "", timeZone: "", rank: .member)
        mine = AccountStore(profile: Profile(firstName: "Alex", lastName: "Morgan", nickname: "", username: "alex", position: "Designer", email: "an@example.com", isFromElsewhere: false, hasMfa: false, passwordChangedMs: 1_711_800_000_000))
        pictures.ask = { [weak self] kind, id in self?.load(kind, id) }
        take(sample.map(Letter.event))
    }

    // MARK: What the person does

    public func row(of channelID: String) -> ChannelRow? { channels[channelID] }

    public func open(channel id: String) {
        visits += 1
        guard channel?.id != id else { return }
        if let from = channel?.id { past = (past + [from]).suffix(50) }
        future = []
        show(channel: id)
    }

    /// What the icon in the Dock says: how many messages are for the person, or a dot when there is
    /// only something new. Nothing for channels they silenced.
    public var badge: String? {
        let channels = sections.flatMap(\.channels).filter { !$0.isMuted }, others = teams.filter { $0.id != team }
        let count = channels.reduce(0) { $0 + Int($1.mentions) } + others.reduce(0) { $0 + Int($1.mentions) }
        if count > 0 { return count > 99 ? "99+" : "\(count)" }
        return channels.contains(where: \.isUnread) || others.contains(where: \.isUnread) ? "•" : nil
    }

    /// The place before this one, or after it.
    public func goBack() { step(from: \.past, to: \.future) }
    public func goForward() { step(from: \.future, to: \.past) }

    private func step(from: ReferenceWritableKeyPath<ChatStore, [String]>, to: ReferenceWritableKeyPath<ChatStore, [String]>) {
        // One that was left or closed since is passed over.
        while let id = self[keyPath: from].popLast() {
            guard channels[id] != nil, id != channel?.id else { continue }
            if let now = channel?.id { self[keyPath: to].append(now) }
            visits += 1
            return show(channel: id)
        }
    }

    private func show(channel id: String) {
        closeThread()
        leaveChannel()
        leaveBoard()
        opened.removeAll { $0 == id }
        opened.insert(id, at: 0)
        channel = made(id, channelID: id)
        shelf = ChannelShelf(channelID: id, workspace: workspace)
        workspace?.openChannel(channelId: id)
        look()
    }

    /// Opens a channel or a chat with what was said there about something.
    public func find(_ words: String, in id: String) {
        open(channel: id)
        shelf?.search()
        shelf?.find(words)
    }

    public func open(board page: BoardStore.Page, words: String = "") {
        visits += 1
        guard board?.page != page else { board?.find(words); return }
        if let from = channel?.id { (past, future) = ((past + [from]).suffix(50), []) }
        closeThread()
        leaveChannel()
        leaveBoard()
        board = BoardStore(page: page, words: words, workspace: workspace)
        board?.start()
        look()
    }

    private func leaveBoard() {
        board?.leave()
        board = nil
    }

    /// Goes to a message in its channel, and to its thread when it is a reply.
    public func go(to row: MessageRow) {
        open(channel: row.channelId)
        shelf?.goal = .init(id: row.id, rootID: row.rootId, timeMs: row.timeMs)
        if !row.rootId.isEmpty { open(thread: row.rootId) }
    }

    public func setSaved(_ row: MessageRow, _ isSaved: Bool) {
        if isSaved { saved.insert(row.id) } else { saved.remove(row.id) }
        board?.keep(only: saved)
        workspace?.setSaved(postId: row.id, isSaved: isSaved)
    }

    // MARK: Channels and their people

    public func loadOpenChannels() {
        openChannelsFailed = nil
        workspace?.browseChannels()
    }

    public func forgetOpenChannels() { (openChannels, openChannelsFailed) = (nil, nil) }

    public func join(_ open: OpenChannel) { if open.isJoined { self.open(channel: open.id) } else { workspace?.joinChannel(channelId: open.id) } }

    /// The new channel opens once the server has made it.
    public func createChannel(name: String, purpose: String, isPrivate: Bool) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        workspace?.createChannel(name: name, handle: Self.handle(for: name), purpose: purpose.trimmingCharacters(in: .whitespacesAndNewlines), isPrivate: isPrivate)
    }

    /// What the address of a channel by this name ends with. Mattermost takes plain letters, digits
    /// and dashes; a name without any gets something of its own.
    static func handle(for name: String) -> String {
        let plain = (name.withPlainD.applyingTransform(.toLatin, reverse: false) ?? name).folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let handle = String(words.joined(separator: "-").prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return handle.count > 1 ? handle : "channel-" + UUID().uuidString.prefix(8).lowercased()
    }

    public func showMembers(of channelID: String) { members = MembersStore(channelID: channelID, workspace: workspace) }
    public func hideMembers() { members = nil }

    // MARK: Forms of bots

    public func send(_ form: BotForm, _ values: [String: String]) {
        (formProblem, isSendingForm) = (nil, true)
        workspace?.answerForm(form: form, channelId: channel?.id ?? thread?.channelID ?? "", values: values, isCancelled: false)
    }

    public func closeForm() {
        guard let form else { return }
        if form.tellsCancel { workspace?.answerForm(form: form, channelId: channel?.id ?? thread?.channelID ?? "", values: [:], isCancelled: true) }
        (self.form, formProblem, isSendingForm) = (nil, nil, false)
    }

    /// Where the person was last besides where they are, filled up with where something happened last.
    public func latest(_ count: Int) -> [ChannelRow] {
        let rest = channels.values.sorted { $0.lastMs > $1.lastMs }.map(\.id)
        var seen: Set<String> = [channel?.id ?? ""], found: [ChannelRow] = []
        for id in opened + rest where found.count < count && seen.insert(id).inserted {
            if let row = channels[id] { found.append(row) }
        }
        return found
    }

    /// Beside the open channel, or beside a page of threads of many channels.
    public func open(thread rootID: String, in channelID: String? = nil) {
        visits += 1
        guard let place = channelID ?? channel?.channelID, thread?.id != rootID else { return }
        closeThread()
        thread = made(rootID, channelID: place)
        workspace?.openThread(channelId: place, rootId: rootID)
        look()
    }

    /// Shown at once. The server's answer comes back as what is true.
    public func change(_ settings: OwnSettings) {
        guard workspace?.setPrefs(prefs: OwnPrefs(desktop: settings.level.rawValue, hasSound: settings.hasSound, countsFirstName: settings.countsFirstName,
                                                  countsEveryone: settings.countsEveryone)) ?? true else { return }
        self.settings = settings
    }

    /// `minutes` ends "do not disturb" by itself.
    public func setPresence(_ presence: Presence, minutes: UInt32 = 0) {
        presences[me.id] = presence
        workspace?.setPresence(presence: presence, minutes: minutes)
    }

    /// `nil` takes the status away.
    public func setStatus(_ status: StatusRow?, clears: Clears = .never) {
        me.status = status
        people[me.id]?.status = status
        workspace?.setStatus(emoji: status?.emoji ?? "", text: status?.text ?? "", clears: clears)
    }

    public func markRead(_ id: String) { workspace?.markRead(channelId: id) }
    public func markUnread(_ id: String) { workspace?.markUnread(channelId: id) }
    public func setFavorite(_ id: String, _ isFavorite: Bool) { workspace?.setFavorite(channelId: id, isFavorite: isFavorite) }
    public func setMuted(_ id: String, _ isMuted: Bool) { workspace?.setMuted(channelId: id, isMuted: isMuted) }
    public func move(channel id: String, to section: String) { workspace?.moveChannel(channelId: id, sectionId: section) }

    /// Takes a conversation out of the sidebar, or leaves a channel.
    public func remove(_ row: ChannelRow) {
        if channel?.id == row.id {
            closeThread()
            leaveChannel()
        }
        if row.kind == .direct || row.kind == .group { workspace?.closeDirect(channelId: row.id) } else { workspace?.leaveChannel(channelId: row.id) }
    }

    /// Opens the conversation with somebody, which may have to be made first.
    public func message(_ person: Person) {
        if let row = channels.values.first(where: { $0.personId == person.id }) { open(channel: row.id) } else { workspace?.messagePeople(personIds: [person.id]) }
    }

    /// A conversation with a few people at once. Mattermost takes seven besides the person.
    public func message(_ people: [Person]) {
        if people.count == 1 { message(people[0]) } else if !people.isEmpty { workspace?.messagePeople(personIds: people.map(\.id)) }
    }

    public static let mostPeople = 7

    /// Somebody is being chosen, or not any more: a big server has thousands of people.
    public func loadDirectory() {
        isChoosingPeople = true
        workspace?.loadDirectory()
    }

    public func forgetDirectory() { (isChoosingPeople, directory) = (false, nil) }

    /// Those one knows already, without asking the server.
    public var everybodyKnown: [Person] { people.values.filter { $0.id != me.id }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    public func loadVersions(of row: MessageRow) {
        versionsPostID = row.id
        (versions, versionsFailed) = (nil, nil)
        workspace?.loadVersions(postId: row.id)
    }

    /// The address of a message, as the web app has it.
    public func address(of row: MessageRow) -> String {
        "https://\(account.host)/\(teams.first { $0.id == team }?.shortName ?? "")/pl/\(row.id)"
    }

    /// The address of a channel or a conversation, as the web app has it.
    public func address(of row: ChannelRow) -> String {
        let team = teams.first { $0.id == self.team }?.shortName ?? ""
        let place = row.personId.flatMap { people[$0]?.username }.map { "messages/@\($0)" } ?? "channels/\(row.shortName)"
        return "https://\(account.host)/\(team)/\(place)"
    }

    public func closeThread() {
        guard let open = thread else { return }
        leave(open)
        thread = nil
        workspace?.closeThread(rootId: open.id)
        look()
    }

    private func made(_ id: String, channelID: String) -> ConversationStore {
        let conversation = ConversationStore(id: id, channelID: channelID, workspace: workspace, edits: edits)
        conversation.files = attached.removeValue(forKey: id) ?? []
        return conversation
    }

    private func leave(_ conversation: ConversationStore) {
        conversation.saveDraft()
        conversation.keepEdit()
        attached[conversation.id] = conversation.files.isEmpty ? nil : conversation.files
    }

    private func leaveChannel() {
        guard let open = channel else { return }
        leave(open)
        shelf?.leave()
        (channel, shelf) = (nil, nil)
        workspace?.closeChannel(channelId: open.id)
        SpareMemory.giveBack()
    }

    public func choose(team id: String) {
        guard id != team else { return }
        closeThread()
        leaveChannel()
        leaveBoard()
        (past, future) = ([], [])
        team = id
        workspace?.chooseTeam(teamId: id)
    }

    /// Gives pictures to the server as emoji for everybody, named after their files.
    public func addEmoji(_ files: [URL]) {
        // Mattermost takes no more than this for one.
        let largest = 512 << 10
        Task {
            var refused: [String] = []
            for file in files {
                let picture = await Task.detached { try? Data(contentsOf: file) }.value
                guard let picture, picture.count <= largest else { refused.append(file.lastPathComponent); continue }
                workspace?.addEmoji(name: emojiName(fileName: file.lastPathComponent), image: picture, fileName: file.lastPathComponent)
            }
            if !refused.isEmpty { told = "Not added, since an emoji may have up to 512 KB: \(refused.joined(separator: ", "))" }
        }
    }

    /// Whether the app is in front, so that what is on screen counts as seen.
    public func setActive(_ isActive: Bool) {
        workspace?.setActive(isActive: isActive)
        if !isActive { SpareMemory.giveBack() }
    }

    public func reconnect() { workspace?.reconnect() }

    /// Drafts and messages are in the database before the app quits.
    public func prepareToQuit() {
        channel?.saveDraft()
        thread?.saveDraft()
        workspace?.flush()
        files.end()
    }

    public func setPinned(_ row: MessageRow, _ isPinned: Bool) { workspace?.setPinned(postId: row.id, isPinned: isPinned) }

    public func signOut() { workspace?.signOut() }

    private func look() { workspace?.lookAt(channelId: channel?.id ?? thread?.channelID ?? "", rootId: thread?.id ?? "") }

    private func load(_ kind: Pictures.Kind, _ id: String) {
        switch kind {
        case .face: workspace?.loadAvatar(personId: id)
        case .emoji: workspace?.loadEmoji(id: id)
        case .image where FilePreviews.makes(id): previews.make(id)
        case .image: workspace?.loadImage(id: id)
        }
    }

    // MARK: What the core says

    enum Letter: Sendable {
        case event(CoreEvent)
        case picture(Pictures.Decoded)
    }

    func take(_ letters: [Letter]) {
        var decoded: [Pictures.Decoded] = []
        for letter in letters {
            switch letter {
            case .picture(let picture): decoded.append(picture)
            case .event(let event): take(event)
            }
        }
        if !decoded.isEmpty { pictures.take(decoded) }
    }

    private func take(_ event: CoreEvent) {
        switch event {
        case .me(let person, let prefs):
            me = person
            settings = OwnSettings(level: .init(rawValue: prefs.desktop) ?? .mention, hasSound: prefs.hasSound, countsFirstName: prefs.countsFirstName, countsEveryone: prefs.countsEveryone)
            hasSettings = true
        case .account(let profile): mine.take(profile)
        case .accountChanged(let task): mine.changed(task)
        case .accountRefused(let task, let reason): mine.refused(task, reason)
        case .mfaKey(let key): mine.take(key)
        case .devices(let devices): mine.take(devices)
        case .apps(let apps): mine.take(apps)
        case .directory(let people) where !isChoosingPeople: _ = people // The panel is closed again.
        case .directory(let people): directory = people.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .versions(let postID, let all): if versionsPostID == postID { versions = (postID, all) }
        case .fetched(let id, let path, let reason): files.take(id, path: path, reason: reason)
        case .editRefused(let postID, let reason):
            edits.refused(postID)
            let isBack = channel?.takeBack(edit: postID) == true || thread?.takeBack(edit: postID) == true
            told = isBack ? reason : "\(reason) Choose Edit on the message to get your words back."
        case .shelf(let id, let kind, let words, let rows): if id.isEmpty { board?.take(rows, kind: kind, words: words) } else if shelf?.channelID == id { shelf?.take(rows, kind: kind, words: words) }
        case .threads(let threads, let isWhole, let hasAnswered): board?.take(threads: threads, isWhole: isWhole, hasAnswered: hasAnswered)
        case .saved(let ids):
            saved = Set(ids)
            board?.keep(only: saved)
        case .channels(let channels): (openChannels, openChannelsFailed) = (channels, nil)
        case .members(let id, let people, let admins): if members?.channelID == id { members?.take(people: people, admins: admins) }
        case .outsiders(let id, let people): if members?.channelID == id { members?.take(outsiders: people) }
        case .form(let new): (form, formProblem, isSendingForm) = (new, nil, false)
        case .formAnswered(let number, let whole, let fields):
            guard form?.number == number else { break }
            isSendingForm = false
            if whole.isEmpty, fields.isEmpty { (form, formProblem) = (nil, nil) } else { formProblem = (whole, fields) }
        case .formFailed(let reason): (formProblem, isSendingForm) = ((reason, [:]), false)
        case .channelFiles(let id, let files): if shelf?.channelID == id { shelf?.take(files) }
        case .pageFailed(let page, let reason):
            switch page {
            case .found where board != nil: board?.failed(reason)
            case .pins, .files, .found: shelf?.failed(page, reason)
            case .threads, .saved: board?.failed(reason)
            case .channels: openChannelsFailed = reason
            case .members: if members?.failed(reason) == true { told = reason }
            case .outsiders: break // The people who are in are there all the same.
            case .directory: directory = isChoosingPeople ? everybodyKnown : nil
            case .versions(let postID): if versionsPostID == postID { versionsFailed = reason }
            case .devices: mine.failed(reason)
            }
        case .teams(let teams, let chosen):
            if self.teams != teams { self.teams = teams }
            if team != chosen { team = chosen }
        case .sidebar(let sections):
            hasSidebar = true
            guard self.sections != sections else { return }
            self.sections = sections
            channels = Dictionary(sections.flatMap(\.channels).map { ($0.id, $0) }) { first, _ in first }
        case .people(let people):
            for person in people {
                if self.people[person.id].map({ $0.picture != person.picture }) ?? false { pictures.renewFace(person.id) }
                self.people[person.id] = person
                if person.id == me.id { me = person }
            }
        case .presences(let new, let seen):
            presences.merge(new) { $1 }
            lastSeen.merge(seen) { $1 }
        case .messages(let place, let changes): conversation(place)?.apply(changes)
        case .history(let place, let atStart, _, let failed): conversation(place)?.history(atStart: atStart, failed: failed)
        case .typing(let place, let names): typing[place] = names.isEmpty ? nil : names
        case .sending(let place, let key, let share): conversation(place)?.sending(key, share)
        case .uploaded(let ids):
            files.adopt(ids)
            pictures.adopt(ids)
        case .draft(let channelID, let rootID, let text, let revision): conversation(rootID.isEmpty ? channelID : rootID)?.take(draft: text, revision: revision)
        case .connection(let link):
            guard self.link != link else { return }
            self.link = link
            if link == .online { pictures.askAgain() }
        case .notify(let title, let body, let channelID, let postID, let rootID, let sound):
            notify(Notice(title: title, body: body, channelID: channelID, rootID: rootID, postID: postID, sound: sound))
        case .serverEmoji(let emoji): self.emoji = emoji
        case .commands(let place, let line, let rows): conversation(place)?.take(commands: rows, for: line)
        case .commandFailed(let place, let line, let reason, let isKept):
            let isBack = isKept || conversation(place)?.takeBack(line) == true
            told = isBack ? reason : "\(reason) (\(line))"
        case .ready(let id): open(channel: id)
        case .told(let message): told = message
        case .ended(let isExpired):
            if isExpired { prepareToQuit() } else { PastedPictures.removeAll() }
            pictures.end()
            files.end()
            workspace = nil
            ended(isExpired)
        case .avatar, .emoji, .image: break // The ear has turned these into pictures.
        }
    }

    private func conversation(_ place: String) -> ConversationStore? {
        channel?.id == place ? channel : thread?.id == place ? thread : nil
    }
}

/// Hears the core on its thread and decodes pictures there.
private final class Ear: WorkspaceListener {
    private let mailbox: Mailbox<ChatStore.Letter>

    private let forTiles: LockedValue<Set<String>>

    init(_ mailbox: Mailbox<ChatStore.Letter>, forTiles: LockedValue<Set<String>>) { (self.mailbox, self.forTiles) = (mailbox, forTiles) }

    func changed(events: [CoreEvent]) {
        mailbox.post(events.map {
            switch $0 {
            case .avatar(let id, let bytes): .picture(.init(.face, id, bytes: bytes))
            case .emoji(let id, let bytes): .picture(.init(.emoji, id, bytes: bytes))
            case .image(let id, let bytes): .picture(.init(.image, id, bytes: bytes, side: forTiles.with { $0.remove(id) } == nil ? Pictures.side : Pictures.tileSide))
            default: .event($0)
            }
        })
    }
}
