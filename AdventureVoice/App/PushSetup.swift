import UIKit
import UserNotifications

/// The signed TestFlight build: whether this app was built with the developer team's capabilities
/// (push, iCloud). Set by the AV_SIGNED build setting; the AltStore build has none of them.
enum SignedBuild {
    static let isSigned = (Bundle.main.object(forInfoDictionaryKey: "AVSignedBuild") as? String) == "YES"
}

/// Registers for remote notifications in the signed build, so iCloud can wake the app when a shared table
/// changes. What a push means is decided by whoever set `onPush` (the iCloud table code).
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Handles a background push; returns whether anything new came in.
    @MainActor static var onPush: (([AnyHashable: Any]) async -> UIBackgroundFetchResult)?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        JoinAlerts.shared.start()          // set before a tapped notification that launched the app is delivered
        if SignedBuild.isSigned { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {}

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            let result = await Self.onPush?(userInfo) ?? .noData
            completionHandler(result)
        }
    }
}
