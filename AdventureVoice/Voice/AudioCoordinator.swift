import AVFoundation
import UIKit

extension Notification.Name {
    /// The story's sound was cut off (a call, Siri, an alarm, headphones unplugged): narration and listening stop.
    static let storyAudioInterrupted = Notification.Name("storyAudioInterrupted")
}

/// The one owner of the app's audio session. Narration, listening, the background keep-alive and voice
/// previews all go through it, so a phone call or a Bluetooth change is handled in one place:
/// - an interruption stops narration and listening cleanly (nothing is left waiting forever),
///   and the session comes back when it ends;
/// - headphones or a car disconnecting count as an interruption, so the story doesn't carry on out loud;
/// - if iOS resets its audio services, the session is set up again.
@MainActor
final class AudioCoordinator {
    static let shared = AudioCoordinator()

    private var mixing = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in AudioCoordinator.shared.interruption(began: began) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let lost = raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            Task { @MainActor in if lost { AudioCoordinator.shared.deviceLost() } }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AudioCoordinator.shared.reset() }
        })
    }

    /// Call once at launch so interruptions are watched from the start.
    func start() {}

    /// Speaking and listening share one session. `mixing` plays alongside other apps without lowering them
    /// (used in the background at a table).
    /// In the background it always mixes: a new turn arriving there (narration, the table chime) used to set the
    /// session to interrupt other apps, which iOS refuses from the background while music or a video plays. The
    /// session then went inactive, the keep-alive stopped, and the phone stopped getting the table's updates.
    func configure(mixing: Bool = false) {
        let background = UIApplication.shared.applicationState == .background
        self.mixing = mixing || background
        let s = AVAudioSession.sharedInstance()
        let shared: AVAudioSession.CategoryOptions = self.mixing ? .mixWithOthers : .duckOthers
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, shared])
        try? s.setActive(true)
        if background { StayActive.shared.restart() }          // keep the keep-alive playing through the change
    }

    private func interruption(began: Bool) {
        if began {
            NotificationCenter.default.post(name: .storyAudioInterrupted, object: nil)
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            StayActive.shared.restart()
        }
    }

    private func deviceLost() {
        NotificationCenter.default.post(name: .storyAudioInterrupted, object: nil)
    }

    private func reset() {
        configure(mixing: mixing)
        NotificationCenter.default.post(name: .storyAudioInterrupted, object: nil)
        StayActive.shared.servicesReset()
    }
}

/// Kept so existing callers read the same; the coordinator owns the session.
enum AudioSessionSetup {
    @MainActor static func configure(mixing: Bool = false) { AudioCoordinator.shared.configure(mixing: mixing) }
}
