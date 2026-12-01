import UIKit

extension TableGuest {
    /// Tells the host this phone's alert topic while the app is closed or in the background, and takes it
    /// back once the player is looking again, so alerts only come when they'd otherwise miss their turn.
    func syncAlerts(background: Bool? = nil) {
        guard let me = state?.you, !(drop is CloudDrop) else { return }      // iCloud tables wake the phone themselves
        let away = background ?? (UIApplication.shared.applicationState != .active)
        let want: String? = TurnAlerts.enabled && away ? TurnAlerts.topic : nil
        if me.alertTopic != want { send(.alerts(topic: want)) }
    }
}
