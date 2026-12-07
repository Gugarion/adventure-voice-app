import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The Live Activity's line: whose move it is, from the same table every phone sees.
final class TableActivityRulesTests: XCTestCase {
    let me = UUID(), sam = UUID(), ana = UUID()

    func seats(declared: Set<UUID> = []) -> [TableActivityRules.Seat] {
        [(me, "Kit"), (sam, "Sam"), (ana, "Ana")].map { TableActivityRules.Seat(id: $0.0, name: $0.1, here: true, declared: declared.contains($0.0)) }
    }

    func status(_ mode: Party.Mode, declared: Set<UUID> = [], active: UUID? = nil, spotlight: UUID? = nil,
                reaction: (asked: [UUID], answered: Set<UUID>)? = nil, vote: (voters: [UUID], voted: Set<UUID>, ends: Date?)? = nil,
                busy: Bool = false, planEnds: Date? = nil) -> TableActivityStatus {
        TableActivityRules.status(mine: [me], seats: seats(declared: declared), mode: mode, active: active, spotlight: spotlight,
                                  reaction: reaction, vote: vote, busy: busy, planEnds: planEnds)
    }

    func testNarrativeFollowsWhoIsUp() {
        XCTAssertEqual(status(.narrative, active: me).headline, "Your turn · 2 waiting")
        XCTAssertEqual(status(.narrative, active: sam).headline, "Waiting for Sam")
    }

    func testEncounterCountsWhoHasMoved() {
        XCTAssertEqual(status(.encounter, declared: [sam]).headline, "Your turn · 1 waiting")
        XCTAssertEqual(status(.encounter, declared: [me]).headline, "Waiting for Sam and Ana")
        let ends = Date().addingTimeInterval(60)
        XCTAssertEqual(status(.plan, planEnds: ends).ends, ends)
        XCTAssertNil(status(.encounter, planEnds: ends).ends)
    }

    func testSpotlightReactionVoteAndBusy() {
        XCTAssertEqual(status(.spotlight, active: me, spotlight: sam).phase, .waiting)
        XCTAssertEqual(status(.narrative, active: sam, reaction: ([me, ana], [])).phase, .yourTurn)
        XCTAssertEqual(status(.narrative, active: me, reaction: ([me, ana], [me])).headline, "Waiting for Ana")
        let ends = Date()
        XCTAssertEqual(status(.narrative, active: sam, vote: ([me, sam], [], ends)).phase, .vote)
        XCTAssertEqual(status(.narrative, active: sam, vote: ([me, sam], [me], ends)).phase, .waiting)
        XCTAssertEqual(status(.narrative, active: me, vote: ([me, sam, ana], [me, ana], nil)).headline, "Waiting for Sam")
        XCTAssertNil(status(.narrative, active: me, vote: ([me, sam], [me], nil)).ends)
        XCTAssertEqual(status(.narrative, active: me, busy: true).headline, "The DM is telling the story")
    }

    func testNames() {
        XCTAssertEqual(TableActivityStatus.names(["Sam", "Ana", "Bo", "Cy"]), "Sam, Ana and 2 more")
        XCTAssertEqual(TableActivityStatus(phase: .waiting).headline, "Waiting for the others")
    }
}
