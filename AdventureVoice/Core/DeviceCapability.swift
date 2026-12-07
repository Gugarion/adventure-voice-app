import Foundation

/// Which AI features a device runs itself. Decided per device and per feature from measurements, not from a list
/// of model names: a device that is too slow doesn't generate on the device at all, and one in between gets the
/// features it can manage. Playing is never affected; only where voices and pictures are made.
enum OnDeviceFeature: String, Codable, CaseIterable, CodingKeyRepresentable {
    case neuralVoices, pictures, descriptionCheck
}

extension OnDeviceFeature {
    /// What a player who asked for it (a tap, or "paint that again") is told when this device doesn't make it right
    /// now, so the request never vanishes without a word. Automatic pictures and voices stay silent.
    var heldNotice: String {
        switch self {
        case .pictures: return "Pictures aren't painted on this phone right now. Settings > On this phone has the details."
        case .neuralVoices: return "This voice isn't made on this phone right now, so it can't play here. Settings > On this phone has the details."
        case .descriptionCheck: return "Description tips aren't made on this phone right now. Settings > On this phone has the details."
        }
    }
}

/// What the device reports about itself. The last three are shown to the player and tie measured timings to
/// this device; the rules don't use them.
struct DeviceFacts: Codable, Hashable {
    var memoryMB: Int
    var freeStorageMB: Int
    var hasFastGraphics: Bool
    var processorCount: Int = 0
    var osVersion: String = ""
    var machine: String = ""            // the hardware model, like "iPhone17,2"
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
    /// What a feature needs before it is even tried, and the speed above which it counts as slow. `slowerThan`
    /// is seconds of work per second of speech for voices, and seconds per picture or per check for the others.
    ///
    /// Starting values, to be tuned on real devices, chosen so that nothing that runs on a phone today stops:
    /// the memory floors are below what each feature already needs free to start (the painter checks for about
    /// 3,200 MB free, Kokoro for 700 MB), so only a device that could never run it is told "not on this device",
    /// and a measured time never says that on its own: however slow, the player may still try.
    struct Bar: Hashable {
        var minMemoryMB: Int
        var minFreeStorageMB: Int
        var needsFastGraphics: Bool
        var slowerThan: Double
    }

    static let bars: [OnDeviceFeature: Bar] = [
        .neuralVoices: Bar(minMemoryMB: 2_000, minFreeStorageMB: 1_000, needsFastGraphics: false, slowerThan: 3.0),
        .pictures: Bar(minMemoryMB: 4_500, minFreeStorageMB: 6_000, needsFastGraphics: true, slowerThan: 300),
        .descriptionCheck: Bar(minMemoryMB: 6_000, minFreeStorageMB: 3_000, needsFastGraphics: false, slowerThan: 30),
    ]

    /// `measured` is what the device's own real runs of this feature took (MeasuredTimings), if it has enough.
    static func answer(_ feature: OnDeviceFeature, facts: DeviceFacts, measured: Double?) -> CapabilityAnswer {
        guard let bar = bars[feature] else { return CapabilityAnswer(verdict: .notOnThisDevice, reason: "Not available.") }
        if facts.memoryMB < bar.minMemoryMB {
            return CapabilityAnswer(verdict: .notOnThisDevice, reason: "This device has too little memory for it.")
        }
        if bar.needsFastGraphics && !facts.hasFastGraphics {
            return CapabilityAnswer(verdict: .notOnThisDevice, reason: "This device's graphics can't run it.")
        }
        if let m = measured {
            if m <= bar.slowerThan { return CapabilityAnswer(verdict: .runsWell, reason: "It runs at a good speed here.") }
            return CapabilityAnswer(verdict: .runsSlowly, reason: "It works here, but slowly.")
        }
        if facts.freeStorageMB < bar.minFreeStorageMB {
            return CapabilityAnswer(verdict: .needsTrial, reason: "Free up some storage to try it on this device.")
        }
        return CapabilityAnswer(verdict: .needsTrial, reason: "This device looks able. Its first runs are timed to check its speed.")
    }

    /// Whether the player may turn it on (after a plain warning when it is slow).
    static func mayTurnOn(_ a: CapabilityAnswer) -> Bool { a.verdict == .runsWell || a.verdict == .runsSlowly }

    /// Whether the device may make it now. A device that hasn't been timed yet runs it, since its real runs are
    /// the trial; a slow one only once the player said "try anyway"; one that can't, never.
    static func mayRun(_ a: CapabilityAnswer, tryAnyway: Bool) -> Bool {
        switch a.verdict {
        case .runsWell, .needsTrial: return true
        case .runsSlowly: return tryAnyway
        case .notOnThisDevice: return false
        }
    }
}

/// How long a device's own real runs of each feature took: seconds per picture, or seconds of work per second
/// of speech. Only the last few count, and a feature needs a few runs before its time is trusted, so one run
/// slowed by a first load or a busy moment doesn't decide anything.
struct MeasuredTimings: Codable, Hashable {
    static let kept = 9
    static let runsNeeded = 3
    private(set) var runs: [OnDeviceFeature: [Double]] = [:]     // oldest first

    mutating func add(_ value: Double, for feature: OnDeviceFeature) {
        guard value.isFinite, value > 0 else { return }
        var list = runs[feature] ?? []
        list.append(value)
        runs[feature] = Array(list.suffix(Self.kept))
    }

    func count(_ feature: OnDeviceFeature) -> Int { runs[feature]?.count ?? 0 }

    /// The middle of the kept runs once there are enough, else nil.
    func measured(_ feature: OnDeviceFeature) -> Double? {
        guard let list = runs[feature], list.count >= Self.runsNeeded else { return nil }
        let sorted = list.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
