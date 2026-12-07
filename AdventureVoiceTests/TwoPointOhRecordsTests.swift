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
        r.setNote(String(repeating: "a", count: 5000), for: .story)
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
        let weak = DeviceFacts(memoryMB: 3_000, freeStorageMB: 20_000, hasFastGraphics: true)
        for f in OnDeviceFeature.allCases {
            let a = DeviceCapabilityRules.answer(f, facts: weak, measured: nil)
            XCTAssertEqual(a.verdict, .notOnThisDevice, f.rawValue)
            XCTAssertFalse(DeviceCapabilityRules.mayTurnOn(a))
        }
        let strong = DeviceFacts(memoryMB: 12_000, freeStorageMB: 60_000, hasFastGraphics: true)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: strong, measured: nil).verdict, .needsTrial)
    }

    func testADeviceInBetweenGetsVoicesButNotPictures() {
        let middle = DeviceFacts(memoryMB: 6_000, freeStorageMB: 30_000, hasFastGraphics: true)
        XCTAssertEqual(DeviceCapabilityRules.answer(.neuralVoices, facts: middle, measured: 0.6).verdict, .runsWell)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: middle, measured: nil).verdict, .notOnThisDevice)
    }

    func testTheTrialDecidesAndSlowIsNeverStartedSilently() {
        let able = DeviceFacts(memoryMB: 8_000, freeStorageMB: 30_000, hasFastGraphics: true)
        let well = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 60)
        let slow = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 200)
        let hopeless = DeviceCapabilityRules.answer(.pictures, facts: able, measured: 900)
        XCTAssertEqual([well.verdict, slow.verdict, hopeless.verdict], [.runsWell, .runsSlowly, .notOnThisDevice])
        XCTAssertTrue(DeviceCapabilityRules.startsByItself(well))
        XCTAssertFalse(DeviceCapabilityRules.startsByItself(slow), "slow is the player's choice, after a warning")
        XCTAssertTrue(DeviceCapabilityRules.mayTurnOn(slow))
        XCTAssertFalse(DeviceCapabilityRules.mayTurnOn(hopeless))
        let noGraphics = DeviceFacts(memoryMB: 16_000, freeStorageMB: 30_000, hasFastGraphics: false)
        XCTAssertEqual(DeviceCapabilityRules.answer(.pictures, facts: noGraphics, measured: nil).verdict, .notOnThisDevice)
    }
}
