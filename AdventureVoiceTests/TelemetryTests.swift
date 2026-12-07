import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Anonymous stats: only listed values are counted, times become bands, nothing is recorded or sent unless the
/// player said yes, saying no empties the queue, old data goes away by itself, and the collector's list of fields
/// is the app's own.
final class TelemetryTests: XCTestCase {
    final class Clock: @unchecked Sendable {
        var now: Date
        init(_ day: String) { now = StatsDay.date(day)!.addingTimeInterval(12 * 3600) }
        func advance(days: Int) { now = now.addingTimeInterval(Double(days) * 86_400) }
    }

    let header = StatsHeader(app: "2.0", build: "120", platform: "ios", osVersion: "27.1", tier: .runsWell)
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func makeStore(_ clock: Clock) -> LocalTelemetry {
        let h = header
        return LocalTelemetry(url: dir.appendingPathComponent("stats.json"), header: { h }, now: { clock.now })
    }

    let picture = StatsRecord.picture(kind: .scene, backend: .pc, model: .from("qwen_image_edit_2511.safetensors"),
                                      width: 1248, height: 832, steps: 6, waitSeconds: 3, paintSeconds: 27,
                                      outcome: .ok, redo: false)

    // MARK: Values

    func testBands() {
        XCTAssertEqual(StatsBands.time(0), "0-5s")
        XCTAssertEqual(StatsBands.time(5), "5-10s")
        XCTAssertEqual(StatsBands.time(27), "20-40s")
        XCTAssertEqual(StatsBands.time(9_999), "160s+")
        XCTAssertEqual(StatsBands.players(1), "1")
        XCTAssertEqual(StatsBands.players(3), "2-3")
        XCTAssertEqual(StatsBands.players(8), "6+")
        XCTAssertEqual(StatsBands.size(width: 1248, height: 832), "standard")
        XCTAssertEqual(StatsBands.size(width: 640, height: 640), "small")
        XCTAssertEqual(StatsBands.voteLimit(hours: nil), "none")
        XCTAssertEqual(StatsBands.voteLimit(hours: 24), "6-24h")
        XCTAssertEqual(StatsBands.length(2_000), "long")
        XCTAssertEqual(StatsBands.effort("extreme"), "other")
    }

    func testModelsAreFamiliesNeverNames() {
        XCTAssertEqual(StatsDMModel.from("claude-opus-5-5"), .opus)
        XCTAssertEqual(StatsDMModel.from("claude-sonnet-5-5"), .sonnet)
        XCTAssertEqual(StatsDMModel.from("claude-something-new"), .otherClaude)
        XCTAssertEqual(StatsDMModel.from("my-own-model"), .other)
        XCTAssertEqual(StatsPictureModel.from("flux-2-klein-4b"), .flux2Klein)
        XCTAssertEqual(StatsPictureModel.from("Brightwater Keep workflow"), .custom)
    }

    func testOnlyListedValuesAreValid() {
        XCTAssertTrue(picture.isValid)
        XCTAssertTrue(StatsRecord.feature(.rewind).isValid)
        XCTAssertTrue(StatsRecord.voice(engine: .kokoro, readySeconds: 12, outcome: .ok).isValid)
        XCTAssertTrue(StatsRecord.dmTurn(model: "claude-opus-5-5", effort: "high", firstWordsSeconds: 2,
                                         totalSeconds: 14, characters: 900, retries: 0, outcome: .ok).isValid)
        XCTAssertTrue(StatsRecord.tableSettings(.init(players: 3, dmModel: "claude-sonnet-5-5")).isValid)
        // Free text, a missing field or an extra one never passes.
        XCTAssertFalse(StatsRecord(event: .feature, fields: ["name": "Mira opened the vault"]).isValid)
        XCTAssertFalse(StatsRecord(event: .feature, fields: [:]).isValid)
        XCTAssertFalse(StatsRecord(event: .feature, fields: ["name": "rewind", "who": "Mira"]).isValid)
        XCTAssertFalse(StatsRecord.tableSettings(.init(pcPreset: "someone's workflow")).isValid)
    }

    func testErrorsBecomeKindsNeverMessages() {
        XCTAssertEqual(StatsOutcome.of(ClaudeClient.APIError(status: 529, message: "Overloaded")), .overloaded)
        XCTAssertEqual(StatsOutcome.of(ClaudeClient.APIError(status: 401, message: "bad key")), .keyRejected)
        XCTAssertEqual(StatsOutcome.of(ClaudeClient.APIError(status: 429, message: "slow down")), .rateLimited)
        XCTAssertEqual(StatsOutcome.of(URLError(.timedOut)), .timeout)
        XCTAssertEqual(StatsOutcome.of(URLError(.cannotConnectToHost)), .unreachable)
        XCTAssertEqual(StatsOutcome.of(CancellationError()), .cancelled)
        XCTAssertEqual(StatsOutcome.of(DMError(message: "Mira's picture failed")), .failed)
    }

    func testHeaderIsCoarse() {
        XCTAssertEqual(header.os, "27")
        XCTAssertTrue(header.isValid)
        XCTAssertFalse(StatsHeader(app: "2.0 beta", build: "1", platform: "ios", osVersion: "27", tier: nil).isValid)
        XCTAssertFalse(StatsHeader(app: "2.0", build: "1", platform: "Mira's phone", osVersion: "27", tier: nil).isValid)
    }

    func testDays() {
        XCTAssertEqual(StatsDay.between("2026-12-01", "2026-12-15"), 14)
        XCTAssertNil(StatsDay.date("2026-02-30"))
        XCTAssertNil(StatsDay.date("someday"))
    }

    // MARK: Consent

    func testNothingIsRecordedBeforeYes() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        XCTAssertEqual(store.consent, .notAsked)
        store.record(picture)
        store.recordSettings(.init(players: 3))
        clock.advance(days: 1)
        store.rollUp()
        XCTAssertTrue(store.outbox.isEmpty)
        XCTAssertTrue(store.breakdown(.picture, "kind").isEmpty, "not even for the phone's own page")
        XCTAssertNil(store.shownAsShared())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.url.path), "not a byte written")
        // A no is the same.
        store.setConsent(.notSharing)
        store.record(picture)
        XCTAssertTrue(store.file.read().local.isEmpty)
    }

    func testTurningSharingOffStopsCountingAndKeepsThePhonesOwnPage() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.setConsent(.sharing)
        store.record(picture)
        store.setConsent(.notSharing)
        store.record(picture)
        XCTAssertEqual(store.breakdown(.picture, "kind").first?.count, 1)
        XCTAssertTrue(store.file.read().pending.isEmpty)
    }

    func testTheUploadAddressIsASettingWithNoDefault() async {
        XCTAssertNil(AddressedTelemetry.base(""))
        XCTAssertNil(AddressedTelemetry.base("   "))
        XCTAssertNil(AddressedTelemetry.base("stats box"))
        XCTAssertNil(AddressedTelemetry.base("ftp://192.168.1.20:8791"))
        XCTAssertEqual(AddressedTelemetry.base(" http://100.64.0.7:8791 ")?.absoluteString, "http://100.64.0.7:8791")
        // With no address, a finished day waits on the phone and nothing is sent.
        let clock = Clock("2026-12-07")
        let local = makeStore(clock)
        let stats = AddressedTelemetry(local: local) { "" }
        stats.setConsent(.sharing)
        stats.record(picture)
        clock.advance(days: 1)
        await stats.flush()
        XCTAssertEqual(local.outbox.count, 1)
        XCTAssertNil(local.file.read().lastSent)
    }

    func testSharingQueuesOneBatchPerFinishedDay() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.record(picture)                    // before the answer: never sent
        store.setConsent(.sharing)
        store.record(picture)
        store.record(picture)
        store.record(.feature(.rewind))
        store.rollUp()
        XCTAssertTrue(store.outbox.isEmpty, "today isn't finished yet")
        clock.advance(days: 1)
        store.rollUp()
        XCTAssertEqual(store.outbox.count, 1)
        let batch = store.outbox[0]
        XCTAssertTrue(batch.isValid)
        XCTAssertEqual(batch.day, "2026-12-07")
        XCTAssertEqual(batch.counts.first { $0.e == .picture }?.n, 2)
        XCTAssertEqual(batch.counts.first { $0.e == .feature }?.n, 1)
    }

    func testSayingNoEmptiesTheQueue() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.setConsent(.sharing)
        store.record(picture)
        clock.advance(days: 1)
        store.rollUp()
        store.record(picture)
        XCTAssertFalse(store.outbox.isEmpty)
        store.setConsent(.notSharing)
        XCTAssertTrue(store.outbox.isEmpty)
        XCTAssertTrue(store.file.read().pending.isEmpty)
    }

    func testOldDataGoesAway() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.setConsent(.sharing)
        store.record(picture)
        clock.advance(days: 1)
        store.rollUp()
        clock.advance(days: 15)
        store.rollUp()
        XCTAssertTrue(store.outbox.isEmpty, "a batch nobody could deliver for two weeks is dropped")
        clock.advance(days: 80)
        store.rollUp()
        XCTAssertTrue(store.file.read().local.isEmpty, "local counts last 90 days")
    }

    func testSettingsAtMostWeekly() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.setConsent(.sharing)
        store.recordSettings(.init(players: 3))
        store.recordSettings(.init(players: 3))
        clock.advance(days: 3)
        store.recordSettings(.init(players: 3))
        XCTAssertEqual(store.breakdown(.tableSettings, "players").first?.count, 1)
        clock.advance(days: 4)
        store.recordSettings(.init(players: 3))
        XCTAssertEqual(store.breakdown(.tableSettings, "players").first?.count, 2)
    }

    func testDeleteLocalKeepsTheAnswer() {
        let clock = Clock("2026-12-07")
        let store = makeStore(clock)
        store.setConsent(.sharing)
        store.record(picture)
        store.deleteLocal()
        XCTAssertEqual(store.consent, .sharing)
        XCTAssertNil(store.shownAsShared())
        XCTAssertTrue(store.breakdown(.picture, "kind").isEmpty)
    }

    func testTheSampleDayIsValid() {
        let store = makeStore(Clock("2026-12-07"))
        XCTAssertTrue(store.sample().isValid)
        XCTAssertEqual(store.sample().day, "2026-12-07")
    }

    func testOffKeepsNothing() {
        let off = OffTelemetry()
        off.record(picture)
        off.setConsent(.sharing)
        XCTAssertEqual(off.consent, .notSharing)
    }

    // MARK: The collector

    /// host/stats/schema.json is what the collector checks batches against. Regenerate it with
    /// STATS_WRITE_SCHEMA=1 swift test --filter TelemetryTests when the list changes.
    func testCollectorSchemaMatchesTheApp() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("host/stats/schema.json")
        let mine = StatsSchema.json()
        if ProcessInfo.processInfo.environment["STATS_WRITE_SCHEMA"] == "1" {
            try (mine + Data("\n".utf8)).write(to: url)
        }
        guard let theirs = try? Data(contentsOf: url) else { throw XCTSkip("host/stats isn't next to the tests here.") }
        XCTAssertEqual(String(decoding: theirs, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                       String(decoding: mine, as: UTF8.self),
                       "host/stats/schema.json is out of date: run STATS_WRITE_SCHEMA=1 swift test --filter TelemetryTests")
    }

    /// With a collector running (STATS_SERVICE_URL, as CI starts one), a day's batch is taken, a second try of
    /// the same batch is harmless, and the outbox empties.
    func testHostBoxDeliversToARealCollector() async throws {
        guard let address = ProcessInfo.processInfo.environment["STATS_SERVICE_URL"], let base = URL(string: address) else {
            throw XCTSkip("No stats collector running.")
        }
        let clock = Clock(StatsDay.key(Date()))
        let local = makeStore(clock)
        let box = HostBoxTelemetry(local: local, base: base)
        box.setConsent(.sharing)
        box.record(picture)
        box.record(.feature(.fateCheck))
        clock.advance(days: 1)
        await box.flush()
        XCTAssertTrue(local.outbox.isEmpty)
        let sent = try XCTUnwrap(local.shownAsShared())
        let again = await box.send(sent)
        XCTAssertEqual(again, .taken, "a resend is accepted and counted once")
        var broken = sent
        broken.counts[0].f["kind"] = "a dragon over Brightwater"
        let refused = await box.send(broken)
        XCTAssertEqual(refused, .refused)
    }
}
