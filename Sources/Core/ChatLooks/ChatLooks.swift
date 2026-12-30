import ChatCore
import DesignSystem
import SwiftUI

/// How channels and people look wherever they are shown.
public extension ChannelKind {
    var symbol: String {
        switch self {
        case .public: "number"
        case .private: "lock"
        case .direct: "person"
        case .group: "person.2"
        }
    }
}

public extension Presence {
    var words: String {
        switch self {
        case .online: "Online"
        case .away: "Away"
        case .busy: "Do not disturb"
        case .offline: "Offline"
        }
    }

    /// "Last seen 3 h ago" for somebody who is not here, as far as the server knows.
    func words(lastSeen: Int64?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard self == .offline || self == .away, let lastSeen, lastSeen > 0 else { return words }
        let date = Date(timeIntervalSince1970: Double(lastSeen) / 1000), minutes = Int(now.timeIntervalSince(date) / 60)
        let time = date.formatted(date: .omitted, time: .shortened)
        let ago = if minutes < 1 { "just now" } else if minutes < 60 { "\(minutes) min ago" } else if calendar.isDate(date, inSameDayAs: now) || minutes < 6 * 60 { "\(minutes / 60) h ago" }
            else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { "yesterday at \(time)" }
            else { "on \(date.formatted(.dateTime.day().month(.abbreviated).year(calendar.isDate(date, equalTo: now, toGranularity: .year) ? .omitted : .defaultDigits)))" }
        return self == .away ? "Away, last seen \(ago)" : "Last seen \(ago)"
    }
}

public extension Theme {
    /// The dot on a face; none while it is not known.
    func sign(of presence: Presence?) -> Face.Sign? {
        switch presence {
        case .online: .init(color(.online))
        case .away: .init(color(.away))
        case .busy: .init(color(.busy))
        case .offline: .init(color(.faint), isRing: true)
        case nil: nil
        }
    }
}

public extension Presence {
    /// Who can answer now comes first.
    var rank: Int {
        switch self {
        case .online: 0
        case .away: 1
        case .busy: 2
        case .offline: 3
        }
    }
}

public extension [ChannelRow] {
    /// Conversations with what is unread first, then by who is here. Otherwise as the server has them.
    func byPresence(_ presences: [String: Presence]) -> [ChannelRow] {
        func rank(_ row: ChannelRow) -> Int {
            if row.isUnread || row.mentions > 0 { return -1 }
            // A group is as good as somebody who is here.
            return row.personId.map { (presences[$0] ?? .offline).rank } ?? 0
        }
        return enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
