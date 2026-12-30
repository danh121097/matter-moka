import ChatBridge
import Foundation
import Observation

/// Every emoji to choose from, and which ones the person uses most.
@MainActor @Observable
public final class EmojiCatalog {
    public static let shared = EmojiCatalog()

    public private(set) var groups: [EmojiGroup] = []
    /// 0 is the yellow one, then from the lightest to the darkest.
    public var tone: Int { didSet { settings.set(tone, forKey: "emojiTone") } }
    private var uses: [String: Int]
    @ObservationIgnored private var byName: [String: EmojiChoice] = [:]
    @ObservationIgnored private let settings: UserDefaults

    /// Shown before the person has used any.
    private static let common = ["+1", "heart", "joy", "fire", "tada", "heart_eyes", "rocket", "eyes", "white_check_mark", "pray", "clap", "smile", "sob",
                                 "thinking_face", "sunglasses", "ok_hand", "100", "wave"]

    /// For the bar over a message, on a server that has them.
    private static let pepes = ["pepelove", "pepelaugh", "pepecry", "pepe-clap", "pepe_wow", "pepe-happy", "pepe-sad"]

    init(settings: UserDefaults = .standard) {
        self.settings = settings
        tone = settings.integer(forKey: "emojiTone")
        uses = settings.dictionary(forKey: "emojiUses") as? [String: Int] ?? [:]
    }

    /// Read once, off the main actor.
    public func load() async {
        guard groups.isEmpty else { return }
        let groups = await Task.detached(priority: .userInitiated) { emojiGroups() }.value
        byName = Dictionary(groups.flatMap(\.emoji).map { ($0.name, $0) }) { first, _ in first }
        self.groups = groups
    }

    /// The person's most used ones, filled up with common ones. `server` are the server's own.
    public func frequent(_ count: Int, server: [EmojiChoice]) -> [EmojiChoice] {
        first(count, of: used(atLeast: 1) + Self.common, server: server)
    }

    /// The few that are one click away: what the person keeps using, then pepes, then common ones.
    public func quick(_ count: Int, server: [EmojiChoice]) -> [EmojiChoice] {
        first(count, of: used(atLeast: 3) + Self.pepes + Self.common, server: server)
    }

    private func used(atLeast least: Int) -> [String] { uses.filter { $0.value >= least }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key) }

    private func first(_ count: Int, of names: [String], server: [EmojiChoice]) -> [EmojiChoice] {
        let own = Dictionary(server.map { ($0.name, $0) }) { first, _ in first }
        var seen = Set<String>(), found: [EmojiChoice] = []
        for name in names where found.count < count && seen.insert(name).inserted {
            if let choice = byName[name] ?? own[name] { found.append(choice) }
        }
        return found
    }

    /// Counts one, and gives the name and character in the chosen skin tone.
    public func use(_ choice: EmojiChoice) -> EmojiTone {
        uses[choice.name, default: 0] += 1
        settings.set(uses, forKey: "emojiUses")
        return toned(choice)
    }

    public func toned(_ choice: EmojiChoice) -> EmojiTone {
        tone > 0 && choice.tones.count >= tone ? choice.tones[tone - 1] : EmojiTone(name: choice.name, glyph: choice.glyph)
    }

    /// The name itself comes first, then names that start with the words.
    public func find(_ words: String, server: [EmojiChoice], most: Int = 90) -> [EmojiChoice] {
        let wanted = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard !wanted.isEmpty else { return [] }
        let plain = wanted.replacing("_", with: " ")
        var exact: [EmojiChoice] = [], start: [EmojiChoice] = [], inside: [EmojiChoice] = []
        for choice in server + groups.flatMap(\.emoji) {
            if choice.name == wanted { exact.append(choice) } else if choice.name.hasPrefix(wanted) { start.append(choice) } else if choice.words.contains(plain) || choice.name.contains(wanted) { inside.append(choice) }
        }
        return Array((exact + start + inside).prefix(most))
    }
}
