import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The records added for 2.0: table rules, fate checks, plans with a usage meter, and what a device can run.
final class TwoPointOhRecordsTests: XCTestCase {
    // MARK: Table rules

    func testEveryDialIsASmallSliderWithWordsForTheDM() {
        XCTAssertEqual(Set(TableRules.dials.map(\.id)).count, TableRules.dials.count, "ids are unique")
        for d in TableRules.dials {
            XCTAssertTrue((2...TableRules.maxStops).contains(d.stops.count), d.id)
            XCTAssertEqual(d.forDM.count, d.stops.count, d.id)
            XCTAssertTrue(d.stops.indices.contains(d.standard), d.id)
        }
    }

    func testRulesAreSetReadAndKept() throws {
        var r = TableRules()
        XCTAssertEqual(r.stop("tone"), 2, "a new table starts on each dial's standard stop")
        XCTAssertTrue(r.set("tone", to: 4))
        XCTAssertFalse(r.set("tone", to: 9), "no such stop")
        XCTAssertFalse(r.set("made-up", to: 1), "no such dial")
        r.setNote("  No spiders, please.  ", for: .content)
        XCTAssertFalse(r.setNote(String(repeating: "a", count: TableRules.maxNoteLength + 1), for: .story), "refused, never cut")
        XCTAssertEqual(r.note(.story), "")
        XCTAssertTrue(r.setNote(String(repeating: "a", count: TableRules.maxNoteLength), for: .story))
        XCTAssertEqual(r.note(.content), "No spiders, please.")
        XCTAssertEqual(r.note(.story).count, TableRules.maxNoteLength)
        r.setNote("   ", for: .story)
        XCTAssertEqual(r.note(.story), "")
        let back = try JSONDecoder().decode(TableRules.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back.stop("tone"), 4)
        XCTAssertEqual(back.note(.content), "No spiders, please.")
    }

    func testRulesFromANewerBuildDontBreakAnOlderOne() throws {
        let json = #"{"stops":{"tone":99,"a-future-dial":3},"notes":{"a-future-page":"x"},"updated":0}"#
        let r = try JSONDecoder().decode(TableRules.self, from: Data(json.utf8))
        XCTAssertEqual(r.stop("tone"), 4, "kept within the stops this build has")
        XCTAssertEqual(r.stop("a-future-dial"), 0)
        XCTAssertFalse(r.forDM.contains("future"))
    }

    func testTheDMReadsTheCurrentRules() {
        var r = TableRules()
        r.set("tone", to: 4)
        r.set("fate", to: 0)
        r.setNote("We like heists.", for: .story)
        let note = r.forDM
        XCTAssertTrue(note.hasPrefix("[[table rules]]"))
        XCTAssertTrue(note.contains("Tone: Grim."))
        XCTAssertTrue(note.contains("No fate checks."))
        XCTAssertTrue(note.contains("In the table's words: We like heists."))
        XCTAssertFalse(note.contains("Content."), "a page with nothing to say is left out")
    }

    // MARK: Fate

    func testTheOddsAlwaysAddUpAndLeanTheRightWay() {
        for difficulty in 0...3 {
            for edge in -1...1 {
                let odds = FateCheck.odds(difficulty: difficulty, edge: edge)
                XCTAssertEqual(odds.map(\.chance).reduce(0, +), 1, accuracy: 1e-9)
                XCTAssertTrue(odds.allSatisfy { $0.chance >= 0 })
            }
            let plain = FateCheck.odds(difficulty: difficulty)[0].chance
            XCTAssertGreaterThan(FateCheck.odds(difficulty: difficulty, edge: 1)[0].chance, plain)
            XCTAssertLessThan(FateCheck.odds(difficulty: difficulty, edge: -1)[0].chance, plain)
        }
        XCTAssertGreaterThan(FateCheck.odds(difficulty: 0)[0].chance, FateCheck.odds(difficulty: 3)[0].chance)
        XCTAssertLessThan(FateCheck.odds(difficulty: 0)[3].chance, 0.05, "disaster stays rare on a gentle table")
    }

    func testARollPicksItsOutcome() {
        XCTAssertEqual(FateCheck.outcome(roll: 0, difficulty: 1), .cleanSuccess)
        XCTAssertEqual(FateCheck.outcome(roll: 0.44, difficulty: 1), .cleanSuccess)
        XCTAssertEqual(FateCheck.outcome(roll: 0.46, difficulty: 1), .successAtCost)
        XCTAssertEqual(FateCheck.outcome(roll: 0.81, difficulty: 1), .setback)
        XCTAssertEqual(FateCheck.outcome(roll: 0.98, difficulty: 1), .disaster)
        XCTAssertEqual(FateCheck.outcome(roll: 1.0, difficulty: 1), .disaster, "an out-of-range roll still lands")
        let r = FateResult(turn: 3, player: nil, outcome: .successAtCost, edge: 0)
        XCTAssertTrue(FateCheck.forDM(r).hasPrefix("[[fate]] The app drew: Success at a cost."))
    }

    // MARK: Plans and usage

    func testTheLocalPlanNeverSaysNo() {
        var used = Usage(); used.turns = 1_000_000; used.pictures = 1_000_000
        XCTAssertEqual(Plan.local.allows(.turn, used: used), .yes)
        XCTAssertEqual(Plan.local.allows(.picture, used: used), .yes)
        XCTAssertTrue(Plan.local.seatFree(taken: 500))
        XCTAssertEqual(Plan.local.hosting(.pictures), .iRunIt)
    }

    func testAPlanOnlyLimitsWhatItsServiceRuns() throws {
        var plan = Plan(id: "example", turnsPerMonth: 400, picturesPerMonth: 150, seats: 4)
        plan.runs = [HostedPart.dm.rawValue: .weRunIt]            // the host still paints on their own PC
        var used = Usage(); used.turns = 399; used.pictures = 9_999
        XCTAssertEqual(plan.allows(.turn, used: used), .yes)
        used.turns = 400
        XCTAssertEqual(plan.allows(.turn, used: used), .limitReached(.turn, limit: 400))
        XCTAssertEqual(plan.allows(.picture, used: used), .yes, "the host's own PC isn't counted")
        XCTAssertTrue(plan.seatFree(taken: 3))
        XCTAssertFalse(plan.seatFree(taken: 4))
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan)), plan)
    }

    func testTheMeterCountsByMonth() {
        var m = UsageMeter()
        let dec = Date(timeIntervalSince1970: 1_796_083_200)      // 2026-12-01 00:00 UTC
        XCTAssertEqual(UsageMeter.month(dec), "2026-12")
        XCTAssertEqual(UsageMeter.month(dec.addingTimeInterval(-1)), "2026-11")
        m.count(.turn, at: dec); m.count(.turn, at: dec); m.count(.picture, 3, at: dec); m.count(.voiceSecond, 42, at: dec)
        m.count(.turn, 0, at: dec)
        m.count(.turn, at: dec.addingTimeInterval(-1))
        XCTAssertEqual(m.usage(at: dec), Usage(turns: 2, pictures: 3, voiceSeconds: 42))
        XCTAssertEqual(m.usage(at: dec.addingTimeInterval(-1)).turns, 1)
        for i in 1...20 { m.count(.turn, at: dec.addingTimeInterval(Double(i) * 32 * 86_400)) }
        XCTAssertEqual(m.months.count, UsageMeter.monthsKept, "old months are dropped")
    }

    func testThePlanSourceTodayIsLocal() async {
        let plan = await LocalPlans().plan()
        XCTAssertEqual(plan, .local)
    }

    // MARK: Device capability

    func testAWeakDeviceGeneratesNothingButAnAbleOneIsTried() {
        let weak = DeviceFacts(memoryMB: 1_500, freeStorageMB: 20_000, hasFastGraphics: true)
        for f in OnDeviceFeature.allCases {
            let a = DeviceCapabilityRules.answer(f, facts: weak, measured: nil)
            XCTAssertEqual(a.verdict, .notOnThisDevice, f.rawValue)
            XCTAssertFalse(DeviceCapabilityRules.mayTurnOn(a))
            XCTAssertFalse(DeviceCapabilityRules.mayRun(a, tryAnyway: true), "trying anyway can't beat a fact")
        }
        let strong = DeviceFacts(memoryMB: 12_000, freeStorageMB: 60_000, hasFastGraphics: true)
        let untried = DeviceCapabilityRules.answer(.pictures, facts: strong, measured: nil)
        XCTAssertEqual(untried.verdict, .needsTrial)
        XCTAssertTrue(DeviceCapabilityRules.mayRun(untried, tryAnyway: false), "its first real runs are the trial")
    }

    func testAFourGigabytePhoneKeepsItsVoicesButCanNeverPaint() {
        // A 4 GB iPhone reports about 3,700 MB: Kokoro runs there today, the painter's 3,200 MB free never fits.
        let small = DeviceFacts(memoryMB: 3_700, freeStorageMB: 30_000, hasFastGraphics: true)
        XCTAssertEqual(DeviceCapabilityRules.answer(.neuralVoices, facts: small, measured: 0.6).verdict, .runsWell)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: small, measured: nil).verdict, .notOnThisDevice)
        // A 6 GB one (about 5,600 MB) is tried, as it is today.
        let six = DeviceFacts(memoryMB: 5_600, freeStorageMB: 30_000, hasFastGraphics: true)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: six, measured: nil).verdict, .needsTrial)
    }

    func testTheTimingsDecideAndSlowIsNeverStartedSilently() {
        let able = DeviceFacts(memoryMB: 8_000, freeStorageMB: 30_000, hasFastGraphics: true)
        let well = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 60)
        let slow = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 400)
        let verySlow = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 5_000)
        XCTAssertEqual([well.verdict, slow.verdict, verySlow.verdict], [.runsWell, .runsSlowly, .runsSlowly],
                       "a measured time alone never says 'not on this device'")
        XCTAssertTrue(DeviceCapabilityRules.mayRun(well, tryAnyway: false))
        XCTAssertFalse(DeviceCapabilityRules.mayRun(slow, tryAnyway: false), "slow is the player's choice, after a warning")
        XCTAssertTrue(DeviceCapabilityRules.mayRun(slow, tryAnyway: true))
        XCTAssertTrue(DeviceCapabilityRules.mayTurnOn(verySlow))
        XCTAssertEqual(DeviceCapabilityRules.answer(.neuralVoices, facts: able, measured: 2.9).verdict, .runsWell)
        XCTAssertEqual(DeviceCapabilityRules.answer(.neuralVoices, facts: able, measured: 3.5).verdict, .runsSlowly)
        let noGraphics = DeviceFacts(memoryMB: 16_000, freeStorageMB: 30_000, hasFastGraphics: false)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: noGraphics, measured: nil).verdict, .notOnThisDevice)
    }

    func testOnlyEnoughRunsMakeATimeAndTheMiddleOneCounts() throws {
        var t = MeasuredTimings()
        t.add(400, for: .pictures)                       // the first picture also loaded the model
        t.add(50, for: .pictures)
        XCTAssertNil(t.measured(.pictures), "two runs aren't enough")
        t.add(60, for: .pictures)
        XCTAssertEqual(t.measured(.pictures), 60)
        t.add(0, for: .pictures); t.add(-3, for: .pictures); t.add(.infinity, for: .pictures)
        XCTAssertEqual(t.count(.pictures), 3, "nonsense times are ignored")
        t.add(70, for: .pictures)
        XCTAssertEqual(t.measured(.pictures), 65, "an even count takes the middle two")
        for _ in 0..<20 { t.add(500, for: .pictures) }
        XCTAssertEqual(t.count(.pictures), MeasuredTimings.kept)
        XCTAssertEqual(t.measured(.pictures), 500, "only recent runs count")
        XCTAssertNil(t.measured(.neuralVoices))
        let json = try JSONEncoder().encode(t)
        XCTAssertTrue(String(decoding: json, as: UTF8.self).contains("\"pictures\""), "kept readable by feature name")
        XCTAssertEqual(try JSONDecoder().decode(MeasuredTimings.self, from: json), t)
    }

    // MARK: Device records

    func tempFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("records-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(name)
    }

    func testTheTrialStoreKeepsTimingsAndTheTryAnywaySwitch() {
        let url = tempFile("trials.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let facts = DeviceFacts(memoryMB: 8_000, freeStorageMB: 30_000, hasFastGraphics: true, machine: "Phone1,1")
        let store = TrialStore(url: url)
        XCTAssertEqual(store.answer(.pictures, facts: facts).verdict, .needsTrial)
        XCTAssertTrue(store.mayRun(.pictures, facts: facts))
        for s in [500.0, 450, 600] { store.record(.pictures, s, on: facts.machine) }
        XCTAssertEqual(store.answer(.pictures, facts: facts).verdict, .runsSlowly)
        XCTAssertFalse(store.mayRun(.pictures, facts: facts))
        store.setTryAnyway(.pictures, true, on: facts.machine)
        XCTAssertTrue(store.mayRun(.pictures, facts: facts))
        XCTAssertTrue(store.mayRun(.neuralVoices, facts: facts), "each feature on its own")

        let reopened = TrialStore(url: url)
        XCTAssertEqual(reopened.trials(on: facts.machine).timings.measured(.pictures), 500)
        XCTAssertTrue(reopened.mayRun(.pictures, facts: facts), "saved in the file")

        var other = facts
        other.machine = "Phone2,1"
        XCTAssertEqual(reopened.answer(.pictures, facts: other).verdict, .needsTrial, "another phone's times don't count")
        reopened.record(.neuralVoices, 0.4, on: other.machine)
        XCTAssertEqual(reopened.trials(on: other.machine).timings.count(.neuralVoices), 1)
        XCTAssertEqual(reopened.trials(on: facts.machine).timings.count(.pictures), 0, "the old phone's record was replaced")
    }

    func testAnUnreadableTrialFileStartsAfresh() throws {
        let url = tempFile("trials.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let store = TrialStore(url: url)
        XCTAssertEqual(store.trials(on: "Phone1,1"), DeviceTrials(machine: "Phone1,1"))
    }

    func testTheUsageStoreCountsAndKeepsOnlyTodaysHosting() {
        let url = tempFile("usage.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let dec = Date(timeIntervalSince1970: 1_796_083_200)      // 2026-12-01 00:00 UTC
        let store = UsageStore(url: url)
        store.count(.turn, at: dec); store.count(.turn, at: dec); store.count(.picture, at: dec)
        store.count(.turn, at: dec.addingTimeInterval(-1))
        XCTAssertEqual(store.usage(at: dec), Usage(turns: 2, pictures: 1, voiceSeconds: 0))
        XCTAssertEqual(store.hosting, .iRunIt)
        store.choose(.weRunIt)
        store.choose(.mixed)
        XCTAssertEqual(store.hosting, .iRunIt, "the others are coming later")
        XCTAssertEqual(HostingChoice.allCases.filter(\.isAvailable), [.iRunIt])
        let reopened = UsageStore(url: url)
        XCTAssertEqual(reopened.usage(at: dec).turns, 2)
        XCTAssertEqual(reopened.usage(at: dec.addingTimeInterval(-1)).turns, 1)
    }

    func testCountingIntoAFolderThatCantBeWrittenDoesNothingQuietly() throws {
        let blocker = tempFile("blocker")
        defer { try? FileManager.default.removeItem(at: blocker.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: blocker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: blocker)                   // a file where the folder should be
        let store = UsageStore(url: blocker.appendingPathComponent("usage.json"))
        store.count(.turn)
        XCTAssertEqual(store.usage().turns, 1, "still counted for this run")
    }
}
