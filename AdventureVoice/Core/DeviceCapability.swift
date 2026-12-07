import Foundation

/// Which AI features a device runs itself. Decided per device and per feature from measurements, not from a list
/// of model names: a device that is too slow doesn't generate on the device at all, and one in between gets the
/// features it can manage. Playing is never affected; only where voices and pictures are made.
enum OnDeviceFeature: String, Codable, CaseIterable {
    case neuralVoices, pictures, descriptionCheck
}

/// What the device reports about itself.
struct DeviceFacts: Codable, Hashable {
    var memoryMB: Int
    var freeStorageMB: Int
    var hasFastGraphics: Bool
}

enum CapabilityVerdict: String, Codable {
    case runsWell           // offered as normal
    case runsSlowly         // off by default, with a plain "Try anyway"
    case notOnThisDevice    // not offered here; made elsewhere or done without
    case needsTrial         // the device looks able; a short timed trial decides
}

struct CapabilityAnswer: Codable, Hashable {
    var verdict: CapabilityVerdict
    var reason: String
}

enum DeviceCapabilityRules {
    /// What a feature needs before it is even tried, and the speed that counts as good or as too slow.
    /// `measure` is seconds of work per second of speech for voices, and seconds per picture or per check for
    /// the others. Starting values, to be tuned on real devices.
    struct Bar: Hashable {
        var minMemoryMB: Int
        var minFreeStorageMB: Int
        var needsFastGraphics: Bool
        var good: Double
        var tooSlow: Double
    }

    static let bars: [OnDeviceFeature: Bar] = [
        .neuralVoices: Bar(minMemoryMB: 4_000, minFreeStorageMB: 1_000, needsFastGraphics: false, good: 1.0, tooSlow: 2.5),
        .pictures: Bar(minMemoryMB: 8_000, minFreeStorageMB: 6_000, needsFastGraphics: true, good: 90, tooSlow: 300),
        .descriptionCheck: Bar(minMemoryMB: 6_000, minFreeStorageMB: 3_000, needsFastGraphics: false, good: 8, tooSlow: 30),
    ]

    /// `measured` is the result of the device's last trial of this feature, if it has run one.
    static func answer(_ feature: OnDeviceFeature, facts: DeviceFacts, measured: Double?) -> CapabilityAnswer {
        guard let bar = bars[feature] else { return CapabilityAnswer(verdict: .notOnThisDevice, reason: "Not available.") }
        if facts.memoryMB < bar.minMemoryMB {
            return CapabilityAnswer(verdict: .notOnThisDevice, reason: "This device has too little memory for it.")
        }
        if bar.needsFastGraphics && !facts.hasFastGraphics {
            return CapabilityAnswer(verdict: .notOnThisDevice, reason: "This device's graphics can't run it.")
        }
        if let m = measured {
            if m <= bar.good { return CapabilityAnswer(verdict: .runsWell, reason: "It ran at a good speed in the trial.") }
            if m <= bar.tooSlow { return CapabilityAnswer(verdict: .runsSlowly, reason: "It works here, but slowly.") }
            return CapabilityAnswer(verdict: .notOnThisDevice, reason: "It was too slow in the trial to be usable.")
        }
        if facts.freeStorageMB < bar.minFreeStorageMB {
            return CapabilityAnswer(verdict: .needsTrial, reason: "Free up some storage to try it on this device.")
        }
        return CapabilityAnswer(verdict: .needsTrial, reason: "This device looks able. A short trial will check its speed.")
    }

    /// Whether the app may start this feature on the device without asking.
    static func startsByItself(_ a: CapabilityAnswer) -> Bool { a.verdict == .runsWell }

    /// Whether the player may turn it on (after a plain warning when it is slow).
    static func mayTurnOn(_ a: CapabilityAnswer) -> Bool { a.verdict == .runsWell || a.verdict == .runsSlowly }
}
