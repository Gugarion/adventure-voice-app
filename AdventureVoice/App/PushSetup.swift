import CloudKit
import UIKit
import UserNotifications

/// Links the app was opened with (invites, rejoin links), also when they arrive through the scene delegate
/// below rather than SwiftUI's onOpenURL.
@MainActor
final class DeepLinks: ObservableObject {
    static let shared = DeepLinks()
    @Published var url: URL?
}

/// Launch set-up, iCloud pushes, and accepting iCloud table invites.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        guard !TestLaunch.layoutGallery else { return true }       // no push or iCloud in the layout tests
        JoinAlerts.shared.start()          // set before a tapped notification that launched the app is delivered
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await CloudTables.shared.subscribe() }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            completionHandler(await CloudTables.shared.handlePush(userInfo))
        }
    }

    /// The scene delegate is what iOS tells when the player accepts an iCloud invite.
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard !TestLaunch.layoutGallery else { return }
        if let metadata = connectionOptions.cloudKitShareMetadata { Task { await CloudTables.shared.accept(metadata) } }
        if let url = connectionOptions.urlContexts.first?.url { DeepLinks.shared.url = url }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { await CloudTables.shared.accept(cloudKitShareMetadata) }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url { DeepLinks.shared.url = url }
    }
}
