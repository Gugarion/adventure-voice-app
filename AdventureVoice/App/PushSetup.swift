import CloudKit
import UIKit
import UserNotifications

/// The signed TestFlight build: whether this app was built with the developer team's capabilities
/// (push, iCloud). Set by the AV_SIGNED build setting; the AltStore build has none of them.
enum SignedBuild {
    static let isSigned = (Bundle.main.object(forInfoDictionaryKey: "AVSignedBuild") as? String) == "YES"
}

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
        JoinAlerts.shared.start()          // set before a tapped notification that launched the app is delivered
        if SignedBuild.isSigned { application.registerForRemoteNotifications() }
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
