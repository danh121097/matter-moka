import ChatCore
import ChatLooks
import Foundation
import Testing
@testable import ChatBridge
@testable import ConversationFeature
@testable import PlacesFeature

@MainActor
struct HomePaneTests {
    @Test func whoWaitsForThePersonComesFirst() {
        func channel(_ id: String, at time: Int64, mentions: UInt32 = 0, unread: Bool = true, muted: Bool = false) -> ChannelRow {
            ChannelRow(id: id, kind: .public, name: id, shortName: id, purpose: "", personId: nil, isUnread: unread, mentions: mentions, isMuted: muted, lastMs: time, preview: "")
        }
        let channels = [channel("old", at: 1), channel("new", at: 9), channel("read", at: 20, unread: false), channel("silenced", at: 30, muted: true), channel("mentioned", at: 2, mentions: 1)]
        let section = ChannelSection(id: "s", name: "s", isFavorites: false, isDirect: false, isOwn: false, isCollapsed: false, channels: channels)
        #expect(HomePane.waiting([section]).map(\.id) == ["mentioned", "new", "old"])
        #expect(HomePane.waiting([section], most: 1).map(\.id) == ["mentioned"])
    }

    @Test(arguments: [(0, "just now"), (25, "25 min ago"), (125, "2 h ago"), (20 * 60, "yesterday at "), (5 * 24 * 60, "on ")]) func whenSomebodyWasLastHere(minutes: Int, wanted: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 15)))
        let seen = Int64(now.timeIntervalSince1970 * 1000) - Int64(minutes) * 60_000
        #expect(Presence.offline.words(lastSeen: seen, now: now, calendar: calendar).hasPrefix("Last seen \(wanted)"))
        #expect(Presence.online.words(lastSeen: seen, now: now) == "Online" && Presence.offline.words(lastSeen: nil) == "Offline")
    }

    @Test func theClockOfSomebodyElseSaysHowFarItIs() throws {
        let date = Date(timeIntervalSince1970: 1_798_617_600), hanoi = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        #expect(PersonCard.time(at: date, in: hanoi, here: hanoi).hasSuffix(", as yours"))
        #expect(PersonCard.time(at: date, in: try #require(TimeZone(identifier: "Europe/Paris")), here: hanoi).hasSuffix(", 6 h behind you"))
        #expect(PersonCard.time(at: date, in: try #require(TimeZone(identifier: "Asia/Kolkata")), here: hanoi).hasSuffix(", 1 h 30 min behind you"))
    }
}
