import AVFoundation
import UIKit
import UserNotifications

/// Keeps the app running while a table is open (hosting, or joined from another phone), so switching to
/// the camera or another app doesn't drop anyone. It plays silence through the app's background audio
/// mode, mixes with other apps' sound so it never interrupts them, and starts again after an
/// interruption (a call, or the camera recording video). While in the background the narrator reads with
/// Apple voices, because iOS doesn't let apps use the GPU there.
@MainActor
final class StayActive {
    static let shared = StayActive()

    /// Settings > Multiplayer: "Stay active in the background while at a table".
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "stayActive") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "stayActive"); shared.update() }
    }

    private var reasons: Set<String> = []
    private var player: AVAudioPlayer?
    private var observers: [NSObjectProtocol] = []
    private var askedForAlerts = false

    var isHolding: Bool { player != nil }

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor in if ended { StayActive.shared.restart() } }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in StayActive.shared.player = nil; StayActive.shared.update() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in StayActive.shared.enteredBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in StayActive.shared.enteringForeground() }
        })
    }

    /// Something needs the app to keep running ("host", "guest").
    func hold(_ reason: String) {
        guard !reasons.contains(reason) else { return }
        reasons.insert(reason)
        askForAlertsOnce()
        update()
    }

    func release(_ reason: String) {
        guard reasons.remove(reason) != nil else { return }
        update()
    }

    private func update() {
        if reasons.isEmpty || !Self.enabled { stop() } else { start() }
    }

    private func start() {
        if let player { if !player.isPlaying { player.play() }; return }
        AudioSessionSetup.configure()
        guard let p = try? AVAudioPlayer(data: Self.silence) else { return }
        p.numberOfLoops = -1
        p.prepareToPlay()
        p.play()
        player = p
    }

    private func stop() {
        player?.stop()
        player = nil
    }

    private func restart() {
        guard player != nil else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
    }

    /// In the background, mix with other apps so music or the camera work as usual.
    private func enteredBackground() {
        guard player != nil else { return }
        AudioSessionSetup.configure(mixing: true)
        player?.play()
    }

    private func enteringForeground() {
        AudioSessionSetup.configure()
        if player != nil { player?.play() }
    }

    private func askForAlertsOnce() {
        guard !askedForAlerts else { return }
        askedForAlerts = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// A banner while the app is in the background ("Mira joined", "The DM answered").
    /// Nothing is shown while the app is on screen.
    static func alert(_ title: String, _ body: String, id: String = UUID().uuidString) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(180))
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// One second of silence as a WAV file (8 kHz, 16-bit mono).
    private static let silence: Data = {
        let rate: UInt32 = 8000, samples: UInt32 = 8000
        let dataBytes = samples * 2
        var d = Data()
        func put(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func put32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        put("RIFF"); put32(36 + dataBytes); put("WAVE")
        put("fmt "); put32(16); put16(1); put16(1); put32(rate); put32(rate * 2); put16(2); put16(16)
        put("data"); put32(dataBytes)
        d.append(Data(count: Int(dataBytes)))
        return d
    }()
}
