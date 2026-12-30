import AppKit
import ChatCore
import UserNotifications

/// Shows what the core found worth telling, and opens the place on a click.
@MainActor
final class Notices: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    var opened: (_ channel: String, _ thread: String) -> Void = { _, _ in }
    /// There is none for an executable outside an app bundle, such as under test.
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        super.init()
        center?.delegate = self
    }

    /// macOS asks the person with the first message there is to tell, not before.
    func post(_ notice: ChatStore.Notice) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.threadIdentifier = notice.channelID
        content.userInfo = ["channel": notice.channelID, "thread": notice.rootID]
        content.sound = notice.sound.map { UNNotificationSound(named: .init("\($0).aiff")) }
        let request = UNNotificationRequest(identifier: notice.postID, content: content, trigger: nil)
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true else { return }
            try? await center.add(request)
        }
    }

    /// They hold what people wrote.
    func removeAll() { center?.removeAllDeliveredNotifications() }

    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let channel = info["channel"] as? String else { return }
        NSApp.activate()
        opened(channel, info["thread"] as? String ?? "")
    }

    func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }
}
