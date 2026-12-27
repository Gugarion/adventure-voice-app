import SwiftUI

@main
struct AdventureVoiceApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings()
    @State private var problem: String?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.dark.rawValue

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // Test builds: the layout UI tests open a sample screen instead of the library.
            if let screen = LayoutGallery.requested {
                LayoutGallery(screen: screen)
                    .hostsWindows()
                    .themed(LayoutGallery.theme)        // Ember, or the theme the layout test asks for
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
            } else {
                mainView
            }
            #else
            mainView
            #endif
        }
        // Stories in iCloud: catch up when the app comes forward, send changes when it goes away. Anonymous stats
        // (only if the player chose to share them) go out when it comes forward.
        .onChange(of: scenePhase) { _, phase in
            guard !TestLaunch.layoutGallery else { return }
            if phase == .active || phase == .background { Task { await StorySync.shared.sync() } }
            if phase == .active { PhoneStats.flush() }        // at launch and on every return; never waited for
        }
    }

    private var mainView: some View {
        HomeView()
            .environmentObject(settings)
            .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .dark).scheme)
            .onAppear {
                StoryStore.shared.onProblem = { problem = $0 }
                TTSHost.watchAppState()
                AudioCoordinator.shared.start()
                TableActivityController.shared.start()
                TableVoices.purgeLeftovers()
                CustomVoices.sweep()
                _ = DataSaver.shared                    // starts watching for Wi-Fi or mobile data
                if StoryStore.shared.savedByNewerApp {
                    problem = "Your stories were saved by a newer version of Adventure Together. Install the latest build before playing, so nothing is lost."
                }
            }
            .alert("Adventure Together", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
            .hostsWindows()                         // where windows asked for inside screens open (WindowHost)
            .appThemed()                            // the player's app theme; story screens set their own
    }
}

/// Whether this copy is for testing: from TestFlight, or built for debugging. Settings > Developer and the debug
/// mirror exist only there. An App Store copy's receipt has another name, so it never shows them; the copy App Review
/// runs may count as a test copy.
enum TestBuild {
    static let isOn: Bool = {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
}

/// The layout UI tests launch an unsigned test build on a simulator, where iCloud and push aren't there and
/// CloudKit stops the app outright. In that launch none of them are touched. Always false in release builds.
enum TestLaunch {
    static let layoutGallery: Bool = {
        #if DEBUG
        return LayoutGallery.requested != nil
        #else
        return false
        #endif
    }()
}
