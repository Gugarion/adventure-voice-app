import XCTest

/// Coming straight back to a table from an alert, and the join/leave notices every phone sees.
final class RejoinRulesTests: XCTestCase {
    func testLinkRoundTrips() {
        let id = UUID()
        for mode in RejoinMode.allCases {
            let link = RejoinLink(table: id, mode: mode)
            XCTAssertEqual(link.url.scheme, "adventurevoice")
            XCTAssertEqual(link.url.host, "rejoin")
            XCTAssertEqual(RejoinLink(link.url), link)
        }
        XCTAssertNil(RejoinLink(URL(string: "adventurevoice://open")!))
        XCTAssertNil(RejoinLink(URL(string: "adventurevoice://rejoin?table=nope&mode=relay")!))
        XCTAssertNil(RejoinLink(URL(string: "adventurevoice://rejoin?table=\(id.uuidString)&mode=carrier-pigeon")!))
        XCTAssertNil(RejoinLink(URL(string: "https://rejoin?table=\(id.uuidString)&mode=relay")!))
    }

    func testModeFollowsHowTheyPlay() {
        XCTAssertEqual(RejoinMode.of(ownTime: true, deviceID: "phone"), .folder)
        XCTAssertEqual(RejoinMode.of(ownTime: false, deviceID: "phone"), .relay)
        XCTAssertEqual(RejoinMode.of(ownTime: false, deviceID: nil), .nearby)
    }

    func testHostAwayWhenTheTableStopsUpdating() {
        let t0 = Date()
        XCTAssertFalse(RejoinRules.hostAway(updated: t0, now: t0.addingTimeInterval(10)))
        XCTAssertTrue(RejoinRules.hostAway(updated: t0, now: t0.addingTimeInterval(61)))
    }

    func testArrivalsAreToldOnceAndKnowReturningPlayers() {
        let sam = UUID(), ana = UUID()
        var n = PresenceNotices(here: [], known: [sam])
        XCTAssertEqual(n.arrived(sam), .rejoined)
        XCTAssertNil(n.arrived(sam))                         // already here
        XCTAssertEqual(n.arrived(ana), .joined)
        XCTAssertEqual(PresenceChange.away.text("Sam"), "Sam stepped away (autopilot)")
        XCTAssertEqual(PresenceChange.rejoined.text("Sam"), "Sam rejoined")
        XCTAssertEqual(PresenceChange.left.text("Sam"), "Sam left the table")
    }

    func testFlappingWithinThirtySecondsIsQuiet() {
        let sam = UUID(), t0 = Date()
        var n = PresenceNotices(here: [sam])
        XCTAssertNil(n.departed(sam, .away, now: t0))
        XCTAssertTrue(n.due(now: t0.addingTimeInterval(20)).isEmpty)
        XCTAssertNil(n.arrived(sam))                         // back before anyone was told: nothing either way
        XCTAssertTrue(n.due(now: t0.addingTimeInterval(40)).isEmpty)
        XCTAssertTrue(n.here.contains(sam))
    }

    func testSettledDeparturesAreToldThenRejoin() {
        let sam = UUID(), t0 = Date()
        var n = PresenceNotices(here: [sam])
        _ = n.departed(sam, .away, now: t0)
        _ = n.departed(sam, .left, now: t0.addingTimeInterval(5))   // upgraded, but the clock keeps its start
        let due = n.due(now: t0.addingTimeInterval(30))
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due.first?.change, .left)
        XCTAssertTrue(n.due(now: t0.addingTimeInterval(90)).isEmpty)  // told once
        XCTAssertEqual(n.arrived(sam), .rejoined)
    }

    func testRemovalIsToldAtOnceAndOnlyForSomeoneThere() {
        let sam = UUID(), ana = UUID(), t0 = Date()
        var n = PresenceNotices(here: [sam])
        XCTAssertEqual(n.departed(sam, .removed, now: t0), .removed)
        XCTAssertNil(n.departed(sam, .away, now: t0))       // already gone: no second notice
        XCTAssertNil(n.departed(ana, .removed, now: t0))
        XCTAssertTrue(n.due(now: t0.addingTimeInterval(60)).isEmpty)
    }

    func testOnlyRecentNoticesAreSent() {
        let t0 = Date()
        let list = (0..<8).map { TableNotice(text: "n\($0)", at: t0.addingTimeInterval(Double($0))) }
            + [TableNotice(text: "old", at: t0.addingTimeInterval(-500))]
        let recent = PresenceNotices.recent(list.sorted { $0.at < $1.at }, now: t0.addingTimeInterval(10))
        XCTAssertEqual(recent.map(\.text), ["n3", "n4", "n5", "n6", "n7"])
    }

    func testStepBackKeepsRemovedPhones() {
        var now = Party()
        now.removedPhones = ["phone-a"]
        XCTAssertEqual(RewindRules.mergeParty(current: now, saved: Party()).removedPhones, ["phone-a"])
    }
}
