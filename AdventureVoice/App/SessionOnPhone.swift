import Foundation
import UIKit

/// What the shared session needs from an iPhone: whether the app is in front, and a call when it comes back.
extension GameSession {
    func platformSetup() {
        appPresence = {
            switch UIApplication.shared.applicationState {
            case .active: return .active
            case .inactive: return .inactive
            case .background: return .background
            @unknown default: return .inactive
            }
        }
        platformHooks.append(PhoneHook(UIApplication.willEnterForegroundNotification) { [weak self] in
            Task { @MainActor in self?.returnedToApp() }
        })
    }
}

/// Listens for one of the phone's notices for as long as it is kept, and stops when it is let go.
final class PhoneHook {
    private let token: NSObjectProtocol

    init(_ name: Notification.Name, _ handler: @escaping @Sendable () -> Void) {
        token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in handler() }
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}
