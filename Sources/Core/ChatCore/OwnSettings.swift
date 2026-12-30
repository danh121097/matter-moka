/// The settings Mattermost keeps for the person, the same on every device.
public struct OwnSettings: Equatable, Sendable {
    public enum Level: String, CaseIterable, Sendable { case all, mention, none }

    /// What a new message has to be to show a notification on a computer.
    public var level = Level.mention
    public var hasSound = true
    /// Their first name counts as a mention.
    public var countsFirstName = false
    /// `@channel`, `@all` and `@here` count.
    public var countsEveryone = true
}
