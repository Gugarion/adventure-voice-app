import Foundation

// Two small records the device keeps about itself, each in one json file: how fast its own voices and pictures
// were (to decide what it makes itself), and what was used each month (shown to the host). Both are written as
// things happen and never fail what they count: a file that can't be written is simply not updated.

/// A small record kept in one json file, safe to read and change from any thread.
final class RecordFile<Record: Codable>: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private var record: Record

    /// Reads the file, or starts from `empty` when there is none or it can't be read.
    init(url: URL, empty: Record) {
        self.url = url
        record = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? empty
    }

    func read() -> Record {
        lock.lock(); defer { lock.unlock() }
        return record
    }

    /// Changes the record and saves it.
    func change(_ edit: (inout Record) -> Void) {
        lock.lock(); defer { lock.unlock() }
        edit(&record)
        guard let data = try? JSONEncoder().encode(record) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Where the app keeps these files: its own Application Support folder, beside the stories.
    static func appFile(_ name: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Device", isDirectory: true).appendingPathComponent(name)
    }
}

/// What this device measured itself doing, and the features the player chose to try although they're slow.
struct DeviceTrials: Codable, Hashable {
    /// The device the timings were measured on. Timings restored onto another phone say nothing about it.
    var machine = ""
    var timings = MeasuredTimings()
    var tryAnyway: Set<OnDeviceFeature> = []
}

/// The timings from real runs (pictures painted, lines voiced) and the verdict they give with the device's facts.
final class TrialStore: @unchecked Sendable {
    static let shared = TrialStore(url: RecordFile<DeviceTrials>.appFile("trials.json"))

    let file: RecordFile<DeviceTrials>

    init(url: URL) {
        file = RecordFile(url: url, empty: DeviceTrials())
    }

    /// The record for this device: empty when it was measured on another one (a backup restored onto a new phone).
    func trials(on machine: String) -> DeviceTrials {
        let t = file.read()
        return t.machine == machine ? t : DeviceTrials(machine: machine)
    }

    /// One real run: seconds per picture, or seconds of work per second of speech.
    func record(_ feature: OnDeviceFeature, _ value: Double, on machine: String) {
        file.change { t in
            if t.machine != machine { t = DeviceTrials(machine: machine) }
            t.timings.add(value, for: feature)
        }
    }

    func setTryAnyway(_ feature: OnDeviceFeature, _ on: Bool, on machine: String) {
        file.change { t in
            if t.machine != machine { t = DeviceTrials(machine: machine) }
            if on { t.tryAnyway.insert(feature) } else { t.tryAnyway.remove(feature) }
        }
    }

    func answer(_ feature: OnDeviceFeature, facts: DeviceFacts) -> CapabilityAnswer {
        DeviceCapabilityRules.answer(feature, facts: facts, measured: trials(on: facts.machine).timings.measured(feature))
    }

    /// Whether the device may make this itself right now.
    func mayRun(_ feature: OnDeviceFeature, facts: DeviceFacts) -> Bool {
        DeviceCapabilityRules.mayRun(answer(feature, facts: facts), tryAnyway: trials(on: facts.machine).tryAnyway.contains(feature))
    }
}

/// What was used each month, and who the host chose to run the game. Only "I run it" exists today.
struct UsageRecord: Codable, Hashable {
    var meter = UsageMeter()
    var hosting = HostingChoice.iRunIt
}

final class UsageStore: @unchecked Sendable {
    static let shared = UsageStore(url: RecordFile<UsageRecord>.appFile("usage.json"))

    let file: RecordFile<UsageRecord>

    init(url: URL) {
        file = RecordFile(url: url, empty: UsageRecord())
    }

    /// Counts something that finished. Never throws and never waits on anything but a tiny file.
    func count(_ kind: Usage.Kind, _ amount: Int = 1, at date: Date = Date()) {
        file.change { $0.meter.count(kind, amount, at: date) }
    }

    func usage(at date: Date = Date()) -> Usage { file.read().meter.usage(at: date) }

    var hosting: HostingChoice { file.read().hosting }

    /// Only "I run it" can be chosen until the others exist.
    func choose(_ hosting: HostingChoice) {
        guard hosting.isAvailable else { return }
        file.change { $0.hosting = hosting }
    }
}
