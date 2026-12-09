import CloudKit
import UIKit
import UserNotifications

/// Links the app was opened with (invites, rejoin links), however they arrive: SwiftUI's onOpenURL, the scene
/// delegate below, or a universal link (an https join link, once the build has a web address and the
/// associated-domains entitlement; see docs/join-links.md). Each is read once, by JoinLink; anything else is ignored.
@MainActor
final class DeepLinks: ObservableObject {
    static let shared = DeepLinks()
    @Published var invite: Invite?
    /// A shared universe file opened from Files, Mail, Messages or AirDrop (Views/UniverseLibraryViews.swift).
    @Published var universeFile: URL?

    func open(_ url: URL) {
        if url.isFileURL, url.pathExtension.lowercased() == UniverseManifest.fileExtension { universeFile = url; return }
        if let i = Invite(url) { invite = i }
    }

    /// A universal link: iOS hands the app the web page it would have opened.
    func open(_ activity: NSUserActivity) {
        guard activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL else { return }
        open(url)
    }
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
        if let url = connectionOptions.urlContexts.first?.url { DeepLinks.shared.open(url) }
        if let activity = connectionOptions.userActivities.first { DeepLinks.shared.open(activity) }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        DeepLinks.shared.open(userActivity)
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { await CloudTables.shared.accept(cloudKitShareMetadata) }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url { DeepLinks.shared.open(url) }
    }
}
