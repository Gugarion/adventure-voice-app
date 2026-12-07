import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Table styles: what the DM reads, the setup tool and the table's vote on a change. Names are made up.
final class TableStyleTests: XCTestCase {
    func table() -> Party {
        var p = Party()
        p.players = [PartyPlayer(name: "Ana"), PartyPlayer(name: "Bo")]
        return p
    }

    func testStyleGoesToTheDM() {
        var party = table()
        XCTAssertTrue(party.header(speaker: nil).contains("Table style: Party."))
        party.style = .storybook
        let h = party.header(speaker: nil)
        XCTAssertTrue(h.contains("Table style: Storybook."))
        XCTAssertTrue(h.contains("No check-ins in this style."))
        XCTAssertFalse(TableStyle.storybook.checksIn)
    }

    func testSetupToolSetsIt() {
        var party = table()
        _ = DMToolRules.applyPartyUpdate(["table_style": "storybook"], to: &party)
        XCTAssertEqual(party.style, .storybook)
        _ = DMToolRules.applyPartyUpdate(["table_style": "chaos"], to: &party)
        XCTAssertEqual(party.style, .storybook, "unknown styles are ignored")
        XCTAssertEqual(TableStyle.named(" Party "), .party)
    }

    func testVotesFromOtherPhones() {
        var party = table()
        let bo = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .proposeStyle("storybook"), player: bo, live: true, party: party), .proposeStyle(bo, .storybook))
        XCTAssertEqual(TableMoveRules.action(for: .styleVote(true), player: bo, live: true, party: party), .none, "no vote open")
        party.styleVote = SkipVote(voters: party.players.map(\.id))
        XCTAssertEqual(TableMoveRules.action(for: .styleVote(true), player: bo, live: true, party: party), .styleVote(bo, true))
    }

    func testOldPartiesLoadAsParty() throws {
        let p = try JSONDecoder().decode(Party.self, from: Data(#"{"players":[]}"#.utf8))
        XCTAssertEqual(p.style, .party)
        XCTAssertNil(p.styleVote)
    }
}
