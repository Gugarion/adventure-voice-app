import UIKit

/// A little extra time from iOS to finish something already under way (a DM turn) when the player switches to
/// another app. Ended when the work ends, or when iOS says the time is up.
@MainActor
final class BackgroundTime {
    private var id: UIBackgroundTaskIdentifier = .invalid

    static func begin(_ name: String) -> BackgroundTime {
        let t = BackgroundTime()
        t.id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak t] in
            MainActor.assumeIsolated { t?.end() }       // iOS calls this on the main thread
        }
        return t
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
