import Foundation
import Metal

// What this iPhone can make itself (Core/DeviceCapability.swift has the rules, Engine/DeviceRecords.swift the
// timings). Playing never depends on it: when a feature isn't made here, its lines are skipped or its pictures
// aren't painted on the phone, exactly as when a voice or picture fails today, and the story goes on.
enum ThisPhone {
    /// Memory, processors and graphics don't change while the app runs; storage is read again on the page.
    static let facts = read()

    static func read() -> DeviceFacts {
        let info = ProcessInfo.processInfo
        let v = info.operatingSystemVersion
        return DeviceFacts(memoryMB: Int(info.physicalMemory / 1_048_576),
                           freeStorageMB: freeStorageMB(),
                           // MLX needs a recent GPU; every iPhone with enough memory to paint has one.
                           hasFastGraphics: MTLCreateSystemDefaultDevice()?.supportsFamily(.metal3) ?? false,
                           processorCount: info.processorCount,
                           osVersion: "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : ""),
                           machine: machine())
    }

    /// Space iOS would make for something the player asked for (it clears caches for it).
    static func freeStorageMB() -> Int {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let bytes = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        return Int(bytes / 1_048_576)
    }

    /// The hardware model, like "iPhone17,2".
    private static func machine() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    static func answer(_ feature: OnDeviceFeature, facts: DeviceFacts = ThisPhone.facts) -> CapabilityAnswer {
        TrialStore.shared.answer(feature, facts: facts)
    }

    /// Whether this phone makes the feature itself right now. Asked where on-phone voices and pictures start.
    static func mayRun(_ feature: OnDeviceFeature) -> Bool {
        TrialStore.shared.mayRun(feature, facts: facts)
    }

    /// One real run, for the timings: seconds per picture, or seconds of work per second of speech.
    static func record(_ feature: OnDeviceFeature, _ value: Double) {
        TrialStore.shared.record(feature, value, on: facts.machine)
    }

    /// A voice that this phone doesn't make right now, so a preview of it would play nothing.
    static func holds(voice profile: VoiceProfile) -> Bool {
        profile.engine.isNeural && !mayRun(.neuralVoices)
    }

    static func setTryAnyway(_ feature: OnDeviceFeature, _ on: Bool) {
        TrialStore.shared.setTryAnyway(feature, on, on: facts.machine)
    }
}
