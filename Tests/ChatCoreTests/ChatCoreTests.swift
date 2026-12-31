import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import ChatBridge
@testable import ChatCore

@MainActor
struct ChatCoreTests {
    private func row(_ key: Int, _ words: String = "") -> MessageRow {
        var row = sampleRows(count: 1).last!
        (row.key, row.author) = ("\(key)", words)
        return row
    }

    private func changes(_ removed: [UInt32] = [], _ inserted: [(Int, MessageRow)] = [], _ updated: [(Int, MessageRow)] = [], count: Int, startsOver: Bool = false) -> ListChanges {
        ListChanges(removed: removed, inserted: inserted.map { PlacedRow(index: UInt32($0.0), row: $0.1) },
                    updated: updated.map { PlacedRow(index: UInt32($0.0), row: $0.1) }, count: UInt32(count), startsOver: startsOver)
    }

    @Test(arguments: [3, 60]) func stepsLeadToTheNewList(added: Int) throws {
        let old = (0..<100).map { row($0) }
        let new = (0..<added).map { ($0, row(1000 + $0)) }
        let steps = changes([99, 5], new, [(added, row(0, "edited"))], count: 98 + added)
        let list = try #require(steps.applied(to: old, make: \.row))
        #expect(list.map(\.key) == (0..<added).map { "\(1000 + $0)" } + (0..<100).filter { ![5, 99].contains($0) }.map(String.init))
        #expect(list[added].author == "edited")
    }

    @Test(arguments: [512, 513, 1024])
    func sampleBatchesArriveInOrderWithoutGaps(count: Int) throws {
        let channel = try #require(ChatStore.sample(messages: count).channel)
        let messages = channel.rows.filter { $0.kind == .message }
        #expect(messages.map(\.id) == (0..<count).map { "sample-\($0)" })
        let expected = sampleRows(count: UInt32(count)).filter { $0.kind == .message }
        #expect(messages.map(\.blocks) == expected.map(\.blocks))
        #expect(messages.allSatisfy { $0.state == .sent })
        #expect(channel.rows.filter { $0.kind == .new }.count == 1)
        #expect(channel.isReady && channel.isAtStart)
    }

    @Test func stepsFromAnEarlierVisitDoNothing() {
        let conversation = ConversationStore(id: "c", channelID: "c", workspace: nil, edits: KeptEdits())
        // The place was closed and opened again; this was still on its way.
        conversation.apply(changes([], [(200, row(1))], count: 201))
        #expect(conversation.rows.isEmpty && !conversation.isReady)
        conversation.apply(changes([], [(0, row(1))], count: 1, startsOver: true))
        #expect(conversation.rows.count == 1 && conversation.isReady)
    }

    @Test func aBurstIsHandedOverInFewGoes() async {
        var goes = 0, letters: [Int] = []
        let mailbox = Mailbox<Int> { goes += 1; letters += $0 }
        await Task.detached { for letter in 0..<1000 { mailbox.post([letter]) } }.value
        while letters.count < 1000 { await Task.yield() }
        #expect(letters == Array(0..<1000))
        #expect(goes < 200)
    }

    @Test func aDraftFromElsewhereNeverReplacesWhatIsBeingWritten() {
        let conversation = ConversationStore(id: "c", channelID: "c", workspace: nil, edits: KeptEdits())
        conversation.take(draft: "from the phone", revision: 2)
        conversation.take(draft: "", revision: 1)
        #expect(conversation.draft == "from the phone")
        conversation.draft = "from the phone, and more"
        conversation.take(draft: "older", revision: 2)
        #expect(conversation.draft == "from the phone, and more")
    }

    @Test func aPictureThatDidNotComeIsAskedForAgainOnceOnline() async {
        let pictures = Pictures()
        var asked: [String] = []
        pictures.ask = { asked.append($1) }
        _ = pictures.image("f1")
        _ = pictures.face("p1")
        await Task { @MainActor in try? await Task.sleep(for: .milliseconds(20)) }.value
        pictures.take([.init(.image, "f1", bytes: nil)])
        #expect(pictures.image("f1") == nil && Set(asked) == ["f1", "p1"])
        pictures.askAgain()
        _ = pictures.image("f1")
        await Task { @MainActor in try? await Task.sleep(for: .milliseconds(20)) }.value
        #expect(asked.count == 4)
    }

    @Test func aKeyThatComesTooLateIsNotKept() {
        let mine = AccountStore()
        mine.setUpMfa()
        mine.leave()
        mine.take(MfaKey(key: "secret", picture: ""))
        mine.refused(.mfa, "No.")
        #expect(mine.key == nil && mine.outcome(of: .mfa) == .idle)
    }

    @Test func anEditLeavesTheDraftAlone() throws {
        let store = ChatStore.sample(messages: 40)
        let channel = try #require(store.channel)
        channel.draft = "half a thought"
        channel.editLast()
        let row = try #require(channel.editing)
        #expect(row.isMine && channel.draft == row.plain)
        channel.draft = "something else"
        channel.endEditing()
        #expect(channel.editing == nil && channel.draft == "half a thought")
        // Refused by the server: the words come back, but not over what is being written.
        channel.edit(row)
        channel.draft = "better words"
        channel.send()
        #expect(channel.draft == "half a thought")
        store.take([.event(.editRefused(postId: row.id, reason: "Too late."))])
        #expect(channel.editing == nil && channel.draft == "half a thought")
        channel.draft = ""
        store.take([.event(.editRefused(postId: row.id, reason: "Too late."))])
        #expect(channel.editing == row && channel.draft == "better words")
    }

    @Test func aLateRefusalLeavesTheNewerEditWhereItWasWritten() throws {
        let store = ChatStore.sample(messages: 40)
        let channel = try #require(store.channel)
        channel.editLast()
        let row = try #require(channel.editing)
        channel.draft = "first edit"
        channel.send()
        channel.edit(row)
        channel.draft = "still writing"
        store.open(channel: "general")
        store.take([.event(.editRefused(postId: row.id, reason: "Too late."))])
        store.goBack()
        let back = try #require(store.channel)
        back.edit(row)
        #expect(back.draft == "still writing")
    }

    @Test(arguments: [true, false], [true, false])
    func editHistoryFollowsTheSelectedMessage(firstFailed: Bool, firstAnsweredLast: Bool) throws {
        let store = ChatStore.sample(messages: 2)
        let messages = try #require(store.channel?.rows.filter { $0.kind == .message })
        let first = try #require(messages.first), second = try #require(messages.dropFirst().first)
        let stale: CoreEvent = firstFailed ? .pageFailed(page: .versions(postId: first.id), reason: "Too late.")
            : .versions(postId: first.id, versions: [])
        store.loadVersions(of: first)
        store.loadVersions(of: second)
        if !firstAnsweredLast {
            store.take([.event(stale)])
            #expect(store.versions == nil && store.versionsFailed == nil)
        }
        store.take([.event(.pageFailed(page: .versions(postId: second.id), reason: "Offline."))])
        #expect(store.versionsFailed == "Offline.")
        store.loadVersions(of: second)
        #expect(store.versions == nil && store.versionsFailed == nil)
        let history = [Version(timeMs: 1, text: "Before")]
        store.take([.event(.versions(postId: second.id, versions: history))])
        if firstAnsweredLast { store.take([.event(stale)]) }
        #expect(store.versions?.postID == second.id && store.versions?.all == history)
        #expect(store.versionsFailed == nil)
    }

    @Test func theArrowsLeadWhereThePersonWas() {
        let store = ChatStore.sample(messages: 1)
        store.open(channel: "general")
        store.open(channel: "random")
        store.goBack()
        #expect(store.channel?.id == "general")
        store.goBack()
        #expect(store.channel?.id == "product-launch" && store.past.isEmpty && store.future == ["random", "general"])
        store.goForward()
        #expect(store.channel?.id == "general")
        store.open(channel: "ios-app")
        #expect(store.future.isEmpty)
    }

    @Test func whatStandsBesideAChannelIsWhatWasAskedForLast() {
        func found(_ key: Int) -> MessageRow {
            var row = row(key)
            (row.id, row.kind) = ("m\(key)", .message)
            return row
        }
        let shelf = ChannelShelf(channelID: "c", workspace: nil)
        shelf.open(.pins)
        shelf.take([row(1)], kind: .pins, words: "")
        #expect(shelf.list?.rows.count == 1)
        shelf.search()
        shelf.find("old")
        shelf.find("new")
        // Neither the pins nor the first search are what the person looks at now.
        shelf.take([row(1)], kind: .pins, words: "")
        shelf.take([found(2)], kind: .found, words: "old")
        shelf.failed(.pins, "No.")
        #expect(shelf.tab == .messages && shelf.hits == nil && shelf.problem == nil)
        shelf.take([found(1), found(2), found(3)], kind: .found, words: "new")
        #expect(shelf.hit?.id == "m3")
        shelf.step(-1)
        // The same again with a name that came later: the person stays where they were.
        shelf.take([found(1), found(2), found(3)], kind: .found, words: "new")
        #expect(shelf.hit?.id == "m2")
        shelf.open(.found)
        #expect(shelf.list?.rows.count == 3)
        shelf.endSearch()
        #expect(shelf.tab == .messages && shelf.hit == nil && shelf.words.isEmpty)
    }

    /// More pictures than are kept here once pushed each other out and were asked for without end.
    @Test func aPageOfManyPicturesAsksForEachOnce() async throws {
        let context = try #require(CGContext(data: nil, width: 860, height: 860, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let large = try #require(context.makeImage()), pictures = Pictures()
        var asked: [String] = [], open = 0, most = 0
        pictures.ask = { _, id in
            asked.append(id)
            open += 1
            most = max(most, open)
            Task {
                try? await Task.sleep(for: .milliseconds(5))
                open -= 1
                pictures.take([.init(id, id == "none" ? nil : large)])
            }
        }
        let ids = (0..<40).map { "f\($0)" }, size = CGSize(width: 440, height: 236)
        let tiles = ids.map { id in Task { await pictures.small.get(id, size, fromTop: false) } }
        for tile in tiles { #expect(await tile.value?.width == 440) }
        #expect(asked.sorted() == ids.sorted() && most <= 4)
        // Scrolling back finds them all there.
        #expect(ids.allSatisfy { pictures.small.here($0, size) != nil })
        #expect(await pictures.small.get("none", size, fromTop: false) == nil)
    }

    @Test func whatWasScrolledPastIsNotFetched() async {
        let pictures = Pictures()
        var asked: [String] = []
        pictures.ask = { _, id in asked.append(id) }
        let size = CGSize(width: 10, height: 10)
        let first = (0..<4).map { n in Task { await pictures.small.get("a\(n)", size, fromTop: false) } }
        for _ in 0..<20 where asked.count < 4 { try? await Task.sleep(for: .milliseconds(5)) }
        let passed = Task { await pictures.small.get("passed", size, fromTop: false) }
        await Task.yield()
        passed.cancel()
        pictures.take((0..<4).map { .init("a\($0)", nil) })
        for task in first { _ = await task.value }
        #expect(await passed.value == nil && !asked.contains("passed"))
    }

    @Test func aChannelGetsAnAddressFromItsName() {
        #expect(ChatStore.handle(for: "Đội Thiết kế 2026!") == "doi-thiet-ke-2026")
        #expect(ChatStore.handle(for: "  -- ").hasPrefix("channel-"))
    }

    @Test func aPageOfThreadsWaitsForTheServerAndLeavesWithTheChannel() {
        let store = ChatStore.sample(messages: 1)
        store.open(board: .threads)
        #expect(store.channel == nil)
        store.take([.event(.threads(threads: [], isWhole: true, hasAnswered: false))])
        #expect(store.board?.threads == nil)
        let thread = ThreadRow(id: "t", channelId: "general", place: "general", authorId: "lena", author: "Lena", first: "Hi", lastAuthor: "", last: "", replies: 2, unread: 2, mentions: 1, lastMs: 5, people: [])
        store.take([.event(.threads(threads: [thread], isWhole: true, hasAnswered: true))])
        store.open(thread: "t", in: "general")
        #expect(store.thread?.channelID == "general" && store.board != nil)
        store.board?.readAll()
        #expect(store.board?.threads?.first?.unread == 0)
        store.goBack()
        #expect(store.board == nil && store.channel?.id == "product-launch" && store.thread == nil)
    }

    @Test func aSavedMessageLeavesThePageWhenItIsNotSavedAnyMore() {
        let store = ChatStore.sample(messages: 1)
        func saved(_ key: Int) -> MessageRow {
            var row = row(key)
            (row.id, row.kind, row.channelId) = ("m\(key)", .message, "general")
            return row
        }
        store.open(board: .saved)
        store.take([.event(.saved(postIds: ["m1", "m2"])), .event(.shelf(channelId: "", kind: .saved, words: "", rows: [saved(1), saved(2)]))])
        store.setSaved(saved(1), false)
        #expect(store.board?.list?.rows.map(\.id) == ["m2"])
        store.go(to: saved(2))
        #expect(store.channel?.id == "general" && store.shelf?.goal?.id == "m2" && store.board == nil)
    }

    @Test func aMemberIsBackWhenTheServerRefuses() throws {
        let store = ChatStore.sample(messages: 1), lena = try #require(store.people["lena"]), marco = try #require(store.people["marco"])
        store.showMembers(of: "general")
        store.take([.event(.members(channelId: "general", people: [lena, marco], admins: ["lena"])), .event(.outsiders(channelId: "general", people: []))])
        store.members?.remove(marco)
        #expect(store.members?.people?.count == 1 && store.members?.outsiders?.count == 1)
        store.take([.event(.pageFailed(page: .members, reason: "You may not."))])
        #expect(store.members?.people?.count == 2 && store.told == "You may not.")
    }

    @Test func aFormStaysOpenWithWhatIsWrong() {
        let store = ChatStore.sample(messages: 1)
        let form = BotForm(number: 1, url: "", callback: "", state: "", title: "T", about: "", fields: [], action: "Send", tellsCancel: false)
        store.take([.event(.form(form: form))])
        store.send(form, [:])
        store.take([.event(.formAnswered(number: 1, problem: "", problems: ["day": "Not a day"]))])
        #expect(store.form != nil && store.formProblem?.fields["day"] == "Not a day")
        store.take([.event(.formAnswered(number: 1, problem: "", problems: [:]))])
        #expect(store.form == nil)
    }

    @Test func aConversationIsOnlyEmptyWhenTheServerSaysSo() {
        let nothing = ListChanges(removed: [], inserted: [], updated: [], count: 0, startsOver: true)
        let store = ConversationStore(id: "c", channelID: "c", workspace: nil, edits: KeptEdits())
        store.apply(nothing)
        #expect(!store.isReady)
        store.history(atStart: true, failed: false)
        #expect(store.isReady && store.isEmpty)
        let offline = ConversationStore(id: "d", channelID: "d", workspace: nil, edits: KeptEdits())
        offline.apply(nothing)
        offline.history(atStart: false, failed: true)
        #expect(offline.isReady && offline.hasFailed)
    }

    @Test func aSearchFindsFilesByTheirNames() {
        func file(_ name: String, in post: String, at time: Int64) -> SharedFile {
            SharedFile(file: FileRow(id: name, name: name, size: 1, kind: .pages, width: 0, height: 0), postId: post, author: "", timeMs: time)
        }
        var message = row(4)
        (message.id, message.kind, message.timeMs) = ("m4", .message, 4)
        let shelf = ChannelShelf(channelID: "c", workspace: nil)
        shelf.search()
        shelf.take([file("Old-prices.xlsx", in: "m2", at: 2), file("hoá đơn.pdf", in: "m1", at: 1), file("prices.csv", in: "m4", at: 4)])
        shelf.find("price")
        // There at once, before the server has said anything about messages.
        #expect(shelf.hits?.map(\.id) == ["m2", "m4"] && shelf.hit?.id == "m4")
        shelf.take([message], kind: .found, words: "price")
        #expect(shelf.hits?.map(\.id) == ["m2", "m4"] && shelf.foundFiles.count == 2)
        shelf.find("hoa don")
        #expect(shelf.hit?.id == "m1")
    }

    @Test func aSearchFromAnywhereOpensItsPlace() {
        let store = ChatStore.sample(messages: 1)
        store.find("prices", in: "random")
        #expect(store.channel?.id == "random" && store.shelf?.isSearching == true && store.shelf?.words == "prices")
        store.open(channel: "general")
        #expect(store.shelf?.isSearching == false)
    }

    @Test func theIconCountsWhatIsForThePerson() {
        func channel(_ id: String, unread: Bool = true, mentions: UInt32 = 0, muted: Bool = false) -> ChannelRow {
            ChannelRow(id: id, kind: .public, name: id, shortName: id, purpose: "", personId: nil, isUnread: unread, mentions: mentions, isMuted: muted, lastMs: 0, preview: "")
        }
        func badge(_ channels: [ChannelRow], elsewhere: UInt32 = 0) -> String? {
            let section = ChannelSection(id: "s", name: "s", isFavorites: false, isDirect: false, isOwn: false, isCollapsed: false, channels: channels)
            // The open team counts itself too, which must not be added twice.
            let teams = [Team(id: "a", shortName: "a", name: "A", isUnread: true, mentions: 7), Team(id: "b", shortName: "b", name: "B", isUnread: elsewhere > 0, mentions: elsewhere)]
            return ChatStore(sample: [.teams(teams: teams, chosen: "a"), .sidebar(sections: [section])]).badge
        }
        #expect(badge([channel("one", mentions: 2), channel("two", mentions: 1)], elsewhere: 4) == "7")
        #expect(badge([channel("one")]) == "•")
        #expect(badge([channel("one", mentions: 3, muted: true), channel("two", unread: false)]) == nil)
        #expect(badge([channel("one", mentions: 120)]) == "99+")
    }

    private func png(_ color: CGColor, side: Int = 1) throws -> Data {
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    @Test func iconsAreRequestedOnceAndCanReturnAfterEviction() async throws {
        let pictures = Pictures()
        let data = try png(.init(red: 1, green: 0, blue: 0, alpha: 1))
        var asked: [String] = []
        pictures.ask = { kind, id in
            asked.append(id)
            pictures.take([.init(kind, id, bytes: data)])
        }
        defer { pictures.ask = { _, _ in } }
        for id in ["face", "emoji"] {
            let get = id == "face" ? pictures.face : pictures.emoji
            for _ in 0..<2 {
                #expect(get(id) == nil && get(id) == nil)
                await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
                #expect(get(id) != nil)
                pictures.rest()
            }
        }
        #expect(asked == ["face", "face", "emoji", "emoji"])
    }

    @Test func aRowLargerThanTheEmojiCacheFinishesDrawing() throws {
        let pictures = Pictures()
        let data = try png(.init(red: 0, green: 1, blue: 0, alpha: 1), side: 96)
        let ids = (0..<200).map { "emoji-\($0)" }
        let emoji = pictures.emojiForRow()
        for id in ids { _ = emoji(id) }
        pictures.take(ids.map { .init(.emoji, $0, bytes: data) })
        #expect(ids.allSatisfy { emoji($0) != nil })
    }

    @Test func aVisibleRowRetriesAnEvictedEmojiAfterReconnecting() async throws {
        let pictures = Pictures()
        let data = try png(.init(red: 0, green: 1, blue: 0, alpha: 1))
        let emoji = pictures.emojiForRow()
        var attempts = 0
        pictures.ask = { [weak pictures] kind, id in
            attempts += 1
            pictures?.take([.init(kind, id, bytes: attempts == 1 ? nil : data)])
        }
        #expect(emoji("e") == nil)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        pictures.rest()
        pictures.askAgain()
        _ = emoji("e")
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(attempts == 2 && emoji("e") != nil)
    }

    @Test func aSessionEndingReleasesPendingTiles() async {
        let pictures = Pictures()
        pictures.ask = { [weak pictures] _, _ in pictures?.end() }
        let tile = await pictures.small.get("photo", CGSize(width: 40, height: 40), fromTop: false)
        #expect(tile == nil)
    }

    @Test func aFailedRefreshLeavesThePreviousAvatar() throws {
        let pictures = Pictures()
        let data = try png(.init(red: 1, green: 0, blue: 0, alpha: 1))
        pictures.take([.init(.face, "person", bytes: data)])
        let original = try #require(pictures.face("person"))
        pictures.renewFace("person")
        pictures.take([.init(.face, "person", bytes: nil)])
        #expect(pictures.face("person") === original)
    }

    @Test func twoPicturesPastedInOneSecondKeepTheirOwnBytes() throws {
        let files = FileManager.default, date = Date.now
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        let red = try png(.init(red: 1, green: 0, blue: 0, alpha: 1)), blue = try png(.init(red: 0, green: 0, blue: 1, alpha: 1))
        try #require(red != blue)
        let first = try PastedPictures.keep(red, in: folder, at: date)
        let second = try PastedPictures.keep(blue, in: folder, at: date)
        #expect(first.lastPathComponent != second.lastPathComponent)
        #expect(try Data(contentsOf: first) == red)
        #expect(try Data(contentsOf: second) == blue)
        #expect(try files.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
        for file in [first, second] {
            #expect(try files.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test func filesWaitWhereTheyWereAttached() {
        let store = ChatStore.sample(messages: 5)
        let file = URL(filePath: "/tmp/a.png")
        store.channel?.files = [file]
        store.open(channel: "general")
        #expect(store.channel?.files == [])
        store.open(channel: "product-launch")
        #expect(store.channel?.files == [file])
    }

    @Test func emojiAreFoundByAnyOfTheirNames() async throws {
        let settings = try #require(UserDefaults(suiteName: "ChatCoreTests"))
        settings.removePersistentDomain(forName: "ChatCoreTests")
        let catalog = EmojiCatalog(settings: settings)
        await catalog.load()
        #expect(catalog.find("thumbsup", server: []).first?.name == "+1")
        #expect(catalog.find("fire", server: []).first?.name == "fire")
        let pepe = EmojiChoice(name: "pepe_sad", glyph: "", id: "e1", words: "pepe sad", tones: [])
        #expect(catalog.find("pepe", server: [pepe]) == [pepe])
        for _ in 0..<2 { _ = catalog.use(pepe) }
        #expect(catalog.frequent(5, server: [pepe]).first == pepe)
        // One click is not a habit yet, so the bar still starts with the pepes of the server.
        var love = pepe
        (love.id, love.name) = ("e9", "pepelove")
        #expect(catalog.quick(2, server: [pepe, love]).map(\.name) == ["pepelove", "+1"])
        for _ in 0..<3 { _ = catalog.use(pepe) }
        #expect(catalog.quick(2, server: [pepe, love]) == [pepe, love])
        catalog.tone = 3
        #expect(catalog.toned(catalog.find("+1", server: [])[0]).glyph == "👍🏽")
        settings.removePersistentDomain(forName: "ChatCoreTests")
    }
}
