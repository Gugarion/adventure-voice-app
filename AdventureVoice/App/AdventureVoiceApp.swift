import SwiftUI

@main
struct AdventureVoiceApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings()
    @State private var problem: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(.orange)
                .onAppear {
                    StoryStore.shared.onProblem = { problem = $0 }
                    TTSHost.watchAppState()
                    AudioCoordinator.shared.start()
                    TableActivityController.shared.start()
                    TableVoices.purgeLeftovers()
                    if StoryStore.shared.savedByNewerApp {
                        problem = "Your stories were saved by a newer version of Adventure Together. Install the latest build before playing, so nothing is lost."
                    }
                }
                .alert("Adventure Together", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(problem ?? "")
                }
        }
        // Stories in iCloud: catch up when the app comes forward, send changes when it goes away.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active || phase == .background { Task { await StorySync.shared.sync() } }
        }
    }
}
