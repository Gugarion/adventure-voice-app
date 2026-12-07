import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Anonymous usage stats (Core/TelemetryEvents.swift says what can be counted). Nothing is counted until the player
// said "Share stats". From then on the phone keeps its counts for its own Table stats page, and a summary of each
// finished day goes into an outbox, which only the HostBox adapter sends anywhere (and only to an address set in
// Settings). Saying no, or turning sharing off later, stops the counting and empties what was waiting. Like the
// other device records, nothing here ever fails what it counts: a file that can't be written is simply not updated.

/// What the player answered when asked. Each phone answers for itself; a host never answers for friends.
enum StatsConsent: String, Codable {
    case notAsked, sharing, notSharing
}

/// Where the game reports what it counts. Callers record and never wait.
protocol TelemetryPort: AnyObject, Sendable {
    func record(_ r: StatsRecord)
    /// The host's table options, counted at most once a week however often this is called.
    func recordSettings(_ s: StatsRecord.TableSettings)
    var consent: StatsConsent { get }
    func setConsent(_ c: StatsConsent)
    /// Rolls finished days into the outbox and, where there is somewhere to send it, sends it.
    func flush() async
}

/// Counts nothing and keeps nothing.
final class OffTelemetry: TelemetryPort, @unchecked Sendable {
    func record(_ r: StatsRecord) {}
    func recordSettings(_ s: StatsRecord.TableSettings) {}
    var consent: StatsConsent { .notSharing }
    func setConsent(_ c: StatsConsent) {}
    func flush() async {}
}

/// What one phone keeps.
struct StatsState: Codable, Hashable {
    var consent = StatsConsent.notAsked
    var local: [String: [String: Int]] = [:]     // day -> record key -> count, kept 90 days for Table stats
    var pending: [String: [String: Int]] = [:]   // the same, for days not yet rolled into the outbox
    var outbox: [StatsBatch] = []
    var lastSent: StatsBatch?                    // for "See what's shared"
    var lastSettingsDay: String?
}

/// How often one value came up.
struct StatsValueCount: Hashable {
    let value: String
    let count: Int
}

/// Counts on the phone while sharing is on. Sends nothing: the outbox fills for HostBoxTelemetry to send.
final class LocalTelemetry: TelemetryPort, @unchecked Sendable {
    static let localDays = 90
    static let outboxDays = 14
    static let settingsEveryDays = 7

    let file: RecordFile<StatsState>
    private let header: @Sendable () -> StatsHeader
    private let now: @Sendable () -> Date

    /// `header` describes the app and phone when a batch is made; `now` is there for tests.
    init(url: URL, header: @escaping @Sendable () -> StatsHeader, now: @escaping @Sendable () -> Date = { Date() }) {
        file = RecordFile(url: url, empty: StatsState())
        self.header = header
        self.now = now
    }

    static func appFile() -> URL { RecordFile<StatsState>.appFile("stats.json") }

    var consent: StatsConsent { file.read().consent }

    func setConsent(_ c: StatsConsent) {
        file.change { s in
            s.consent = c
            if c != .sharing { s.pending = [:]; s.outbox = [] }
        }
    }

    /// Before the player said yes, and after a no, nothing is written at all.
    func record(_ r: StatsRecord) {
        guard r.isValid, consent == .sharing else { return }
        let today = StatsDay.key(now())
        file.change { s in
            guard s.consent == .sharing else { return }
            s.local[today, default: [:]][r.key, default: 0] += 1
            s.pending[today, default: [:]][r.key, default: 0] += 1
        }
    }

    func recordSettings(_ settings: StatsRecord.TableSettings) {
        let r = StatsRecord.tableSettings(settings)
        guard r.isValid, consent == .sharing else { return }
        let today = StatsDay.key(now())
        var due = false
        file.change { s in
            due = s.lastSettingsDay.flatMap { StatsDay.between($0, today) }.map { $0 >= Self.settingsEveryDays } ?? true
            if due { s.lastSettingsDay = today }
        }
        if due { record(r) }
    }

    /// Finished days that were counted while sharing become one batch each; batches waiting too long are dropped,
    /// and so are local counts older than 90 days.
    func rollUp() {
        let kept = file.read()
        if kept.pending.isEmpty && kept.outbox.isEmpty && kept.local.isEmpty { return }      // nothing to tidy: no write
        let today = StatsDay.key(now())
        let head = header()
        file.change { s in
            for day in s.pending.keys.sorted() where day < today {
                let counts = (s.pending[day] ?? [:]).compactMap { key, n -> StatsBatch.Count? in
                    StatsRecord(key: key).map { StatsBatch.Count(e: $0.event, f: $0.fields, n: min(n, StatsBatch.maxCount)) }
                }.sorted { ($0.e.rawValue, $0.f.description) < ($1.e.rawValue, $1.f.description) }
                s.pending[day] = nil
                guard !counts.isEmpty else { continue }
                for chunk in stride(from: 0, to: counts.count, by: StatsBatch.maxCounts) {
                    let part = Array(counts[chunk..<min(chunk + StatsBatch.maxCounts, counts.count)])
                    s.outbox.append(StatsBatch(nonce: StatsBatch.newNonce(), day: day, header: head, counts: part))
                }
            }
            s.outbox.removeAll { b in (StatsDay.between(b.day, today) ?? Int.max) > Self.outboxDays || !b.isValid }
            for day in s.local.keys where (StatsDay.between(day, today) ?? Int.max) >= Self.localDays { s.local[day] = nil }
        }
    }

    func flush() async { rollUp() }

    var outbox: [StatsBatch] { file.read().outbox }

    /// The collector took it (or refused it for good): it leaves the outbox.
    func done(_ batch: StatsBatch, sent: Bool) {
        file.change { s in
            s.outbox.removeAll { $0.nonce == batch.nonce }
            if sent { s.lastSent = batch }
        }
    }

    /// Exactly what was last sent, or what today would send so far; nil when there's nothing to show.
    func shownAsShared() -> StatsBatch? {
        let s = file.read()
        if let last = s.lastSent { return last }
        if let waiting = s.outbox.last { return waiting }
        let today = StatsDay.key(now())
        let counts = (s.pending[today] ?? s.local[today] ?? [:]).compactMap { key, n in
            StatsRecord(key: key).map { StatsBatch.Count(e: $0.event, f: $0.fields, n: n) }
        }.sorted { ($0.e.rawValue, $0.f.description) < ($1.e.rawValue, $1.f.description) }
        return counts.isEmpty ? nil : StatsBatch(nonce: String(repeating: "0", count: 32), day: today, header: header(), counts: counts)
    }

    /// A made-up day, for "See what's shared" while nothing has been counted: the shape of what would be sent.
    func sample() -> StatsBatch {
        let records: [(StatsRecord, Int)] = [
            (.dmTurn(model: "claude-opus-5-5", effort: "medium", firstWordsSeconds: 3, totalSeconds: 18, characters: 900,
                     retries: 0, outcome: .ok), 14),
            (.picture(kind: .scene, backend: .pc, model: .qwenImageEdit, width: 1344, height: 768, steps: 5,
                      waitSeconds: 2, paintSeconds: 35, outcome: .ok, redo: false), 9),
            (.voice(engine: .kokoro, readySeconds: 6, outcome: .ok), 1),
            (.feature(.rewind), 1),
        ]
        return StatsBatch(nonce: String(repeating: "0", count: 32), day: StatsDay.key(now()), header: header(),
                          counts: records.map { StatsBatch.Count(e: $0.0.event, f: $0.0.fields, n: $0.1) })
    }

    /// For the host's Table stats page: over the last `days` days, how often each value of one field came up.
    func breakdown(_ event: StatsEvent, _ field: String, days: Int = 30) -> [StatsValueCount] {
        let today = StatsDay.key(now())
        var totals: [String: Int] = [:]
        for (day, keys) in file.read().local where (StatsDay.between(day, today) ?? Int.max) < days {
            for (key, n) in keys {
                guard let r = StatsRecord(key: key), r.event == event, let v = r.fields[field] else { continue }
                totals[v, default: 0] += n
            }
        }
        let order = StatsSchema.fields[event]?[field] ?? []
        return totals.map { StatsValueCount(value: $0.key, count: $0.value) }
            .sorted { (order.firstIndex(of: $0.value) ?? .max) < (order.firstIndex(of: $1.value) ?? .max) }
    }

    /// Delete local stats: everything this phone counted, waiting or sent. The answer to the question stays.
    func deleteLocal() {
        file.change { s in
            s = StatsState(consent: s.consent)
        }
    }
}

/// Counts like LocalTelemetry and sends each finished day to a stats collector (host/stats in this repo).
/// `base` is a setting: the host box over the tailnet today, its public address once there is one.
final class HostBoxTelemetry: TelemetryPort, @unchecked Sendable {
    let local: LocalTelemetry
    let base: URL
    private let session: URLSession

    init(local: LocalTelemetry, base: URL, session: URLSession = .shared) {
        self.local = local
        self.base = base
        self.session = session
    }

    func record(_ r: StatsRecord) { local.record(r) }
    func recordSettings(_ s: StatsRecord.TableSettings) { local.recordSettings(s) }
    var consent: StatsConsent { local.consent }
    func setConsent(_ c: StatsConsent) { local.setConsent(c) }

    /// Sends what's waiting, oldest first. Stops at the first batch that can't be delivered now (collector off,
    /// no network) and tries again next time; a batch the collector refuses is dropped rather than resent forever.
    func flush() async {
        local.rollUp()
        guard local.consent == .sharing else { return }
        for batch in local.outbox {
            switch await send(batch) {
            case .taken: local.done(batch, sent: true)
            case .refused: local.done(batch, sent: false)
            case .later: return
            }
        }
    }

    enum Delivery { case taken, refused, later }

    func send(_ batch: StatsBatch) async -> Delivery {
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return .later }
        parts.path = (parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path) + "/stats"
        guard let url = parts.url, let body = try? JSONEncoder().encode(batch) else { return .later }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        guard let (_, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .later }
        switch status {
        case 200..<300: return .taken
        case 400, 413, 415, 422: return .refused
        default: return .later
        }
    }
}

/// The app's stats: counted on the phone, and sent to the address set in Settings when there is one. The address
/// is read at every flush, so setting or clearing it takes effect without a restart; empty means the counts stay
/// on the phone. There is no built-in address.
final class AddressedTelemetry: TelemetryPort, @unchecked Sendable {
    let local: LocalTelemetry
    private let address: @Sendable () -> String

    init(local: LocalTelemetry, address: @escaping @Sendable () -> String) {
        self.local = local
        self.address = address
    }

    func record(_ r: StatsRecord) { local.record(r) }
    func recordSettings(_ s: StatsRecord.TableSettings) { local.recordSettings(s) }
    var consent: StatsConsent { local.consent }
    func setConsent(_ c: StatsConsent) { local.setConsent(c) }

    func flush() async {
        guard let base = Self.base(address()) else { return local.rollUp() }
        await HostBoxTelemetry(local: local, base: base).flush()
    }

    /// An http or https address with a host; anything else counts as no address.
    static func base(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else { return nil }
        return url
    }
}

extension StatsOutcome {
    /// How a thrown error is counted. Only the kind of failure is kept, never its message.
    static func of(_ error: Error) -> StatsOutcome {
        if error is CancellationError { return .cancelled }
        if let api = error as? ClaudeClient.APIError {
            switch api.status {
            case 401, 403: return .keyRejected
            case 429: return .rateLimited
            case 529: return .overloaded
            case 0: return .network
            default: return api.status >= 500 ? .overloaded : .failed
            }
        }
        if let url = error as? URLError {
            switch url.code {
            case .cancelled: return .cancelled
            case .timedOut: return .timeout
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return .unreachable
            default: return .network
            }
        }
        return .failed
    }
}
