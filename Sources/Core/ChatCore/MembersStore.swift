import ChatBridge
import Observation

/// Who is in a channel, and who could be. What the person changes shows at once and is taken back
/// when the server refuses it.
@MainActor @Observable
public final class MembersStore {
    public let channelID: String
    /// `nil` until the server has answered.
    public private(set) var people: [Person]?
    public private(set) var admins: Set<String> = []
    /// People of the team who are not in the channel; `nil` until the server has answered.
    public private(set) var outsiders: [Person]?
    public private(set) var problem: String?
    @ObservationIgnored private var before: (people: [Person]?, outsiders: [Person]?)?
    @ObservationIgnored private let workspace: Workspace?

    init(channelID: String, workspace: Workspace?) {
        (self.channelID, self.workspace) = (channelID, workspace)
        load()
    }

    public func load() {
        problem = nil
        workspace?.loadMembers(channelId: channelID)
        workspace?.loadOutsiders(channelId: channelID)
    }

    public func add(_ person: Person) {
        before = (people, outsiders)
        people?.append(person)
        outsiders?.removeAll { $0.id == person.id }
        workspace?.addMembers(channelId: channelID, personIds: [person.id])
    }

    public func remove(_ person: Person) {
        before = (people, outsiders)
        people?.removeAll { $0.id == person.id }
        outsiders?.append(person)
        workspace?.removeMember(channelId: channelID, personId: person.id)
    }

    func take(people: [Person], admins: [String]) { (self.people, self.admins, problem) = (people, Set(admins), nil) }
    func take(outsiders: [Person]) { self.outsiders = outsiders }

    /// Whether the reason is for a change that is taken back, which has to be told.
    func failed(_ reason: String) -> Bool {
        guard let before, people != nil else {
            if people == nil { problem = reason }
            return false
        }
        (people, outsiders, self.before) = (before.people, before.outsiders, nil)
        return true
    }
}
