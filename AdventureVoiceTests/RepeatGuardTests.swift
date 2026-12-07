import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A choice tapped once must never reach the DM more than once.
final class RepeatGuardTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testTheSameSubmissionIsHeldBackWithinTheWindow() {
        var g = RepeatGuard(window: 10)
        let k = RepeatGuard.key("act", player: nil, "A) Open the gate")
        XCTAssertTrue(g.allow(k, now: t0))
        XCTAssertFalse(g.allow(k, now: t0.addingTimeInterval(0.2)))
        XCTAssertFalse(g.allow(k, now: t0.addingTimeInterval(9.9)))
        XCTAssertTrue(g.allow(k, now: t0.addingTimeInterval(10)))
    }

    func testDifferentThingsGoThrough() {
        var g = RepeatGuard()
        let sam = UUID(), ana = UUID()
        XCTAssertTrue(g.allow(RepeatGuard.key("act", player: sam, "A) Run"), now: t0))
        XCTAssertTrue(g.allow(RepeatGuard.key("act", player: ana, "A) Run"), now: t0))      // another player
        XCTAssertTrue(g.allow(RepeatGuard.key("act", player: sam, "B) Hide"), now: t0))     // another choice
        XCTAssertTrue(g.allow(RepeatGuard.key("ask", player: sam, "A) Run"), now: t0))      // another kind
        // Spacing and case don't make it a different submission.
        XCTAssertFalse(g.allow(RepeatGuard.key("act", player: sam, "  a) run "), now: t0))
    }

    func testCheckingAloneDoesntCount() {
        var g = RepeatGuard()
        let k = RepeatGuard.key("act", player: nil, "x")
        XCTAssertFalse(g.isRepeat(k, now: t0))
        XCTAssertFalse(g.isRepeat(k, now: t0))       // a move the busy DM didn't take can come back
        g.note(k, now: t0)
        XCTAssertTrue(g.isRepeat(k, now: t0.addingTimeInterval(1)))
    }
}
