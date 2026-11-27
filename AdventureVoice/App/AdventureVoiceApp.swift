import SwiftUI

@main
struct AdventureVoiceApp: App {
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(.orange)
        }
    }
}
