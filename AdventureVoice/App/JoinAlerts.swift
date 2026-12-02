import Foundation
import UserNotifications
import UIKit

/// "Sam wants to join": a notification with Allow and Not now while the host's phone is in another app
/// (the table stays open in the background with Stay at the table on). Inside the app, a banner on the
/// story screen asks instead. Also the app's one notification delegate: tapping any other notification
/// that carries a link (a turn alert's rejoin link) opens it.
@MainActor
final class JoinAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = JoinAlerts()
    static let category = "join-request"
    private static let allow = "allow", notNow = "not-now"

    /// The table whose requests the notification buttons answer.
    weak var table: TableHost?

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let allow = UNNotificationAction(identifier: Self.allow, title: "Allow", options: [])
        let notNow = UNNotificationAction(identifier: Self.notNow, title: "Not now", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [allow, notNow],
                                                                 intentIdentifiers: [], options: [])])
    }

    /// Tells the host about a phone asking to join, when the app isn't on screen.
    func post(name: String, request: UUID, table: TableHost) {
        self.table = table
        guard UIApplication.shared.applicationState != .active else { return }     // the banner asks instead
        let content = UNMutableNotificationContent()
        content.title = "\(name) wants to join"
        content.body = "Allow them to join your table?"
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.userInfo = ["request": request.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "join-\(request.uuidString)", content: content, trigger: nil))
    }

    /// Takes the notification away once the request is answered on screen or has gone.
    func clear(_ request: UUID) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["join-\(request.uuidString)"])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let id = (response.notification.request.content.userInfo["request"] as? String).flatMap(UUID.init(uuidString:))
        let userInfo = response.notification.request.content.userInfo
        let link = (userInfo["link"] as? String).flatMap(URL.init(string:))
            ?? CloudTables.nudgeStory(userInfo).map { RejoinLink(table: $0, mode: .cloud).url }      // "Your turn" from iCloud
        Task { @MainActor in
            if let link, action == UNNotificationDefaultActionIdentifier {
                UIApplication.shared.open(link)
                completionHandler()
                return
            }
            if let id, let table = self.table, let r = table.requests.first(where: { $0.id == id }) {
                if action == Self.allow { table.answer(r, allow: true) }
                else if action == Self.notNow { table.answer(r, allow: false) }
                // A plain tap opens the app, where the banner asks.
            }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Join requests show as a banner in the app itself, and "Your turn" isn't needed for the table on screen;
        // other alerts appear as usual.
        let content = notification.request.content
        let join = content.categoryIdentifier == Self.category
        let nudge = CloudTables.nudgeStory(content.userInfo)?.uuidString
        Task { @MainActor in
            completionHandler(join || (nudge != nil && nudge == TableGuest.activeStory) ? [] : [.banner, .sound])
        }
    }
}
