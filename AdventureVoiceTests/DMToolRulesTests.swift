import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The rules behind the DM's tools. Players and names are made up.
final class DMToolRulesTests: XCTestCase {
    func testPartialDocumentsAreRefused() {
        let old = String(repeating: "x", count: 5000)
        XCTAssertTrue(DMToolRules.looksPartial(old: old, new: String(repeating: "y", count: 1000)))
        XCTAssertFalse(DMToolRules.looksPartial(old: old, new: String(repeating: "y", count: 2500)))
        XCTAssertFalse(DMToolRules.looksPartial(old: "short", new: "s"))      // small documents can shrink freely
    }

    func testResultBlock() {
        let r = DMToolRules.result(id: "t1", "Saved.", error: false)
        XCTAssertEqual(r["type"]?.stringValue, "tool_result")
        XCTAssertEqual(r["tool_use_id"]?.stringValue, "t1")
        XCTAssertEqual(r["is_error"]?.boolValue, false)
    }

    func testLoreItemsSkipIncompleteEntries() throws {
        let input: JSON = ["entries": [["term": " Harbor Ward ", "description": "The docks.", "aliases": ["the Ward", ""], "key": "Ward"],
                                       ["term": "", "description": "no term"],
                                       ["term": "Lantern"]]]
        let items = try XCTUnwrap(DMToolRules.loreItems(input))
        XCTAssertEqual(items, [DMToolRules.LoreItem(term: "Harbor Ward", description: "The docks.", aliases: ["the Ward"], key: "ward")])
        XCTAssertNil(DMToolRules.loreItems([:]))
    }

    func testPronunciationsMergeByTermAndScope() throws {
        let start = [Pronunciation(term: "Ka", sounds: "KAH", scope: .universe)]
        let input: JSON = ["entries": [["term": "Ka", "sounds_like": "KAY"],
                                       ["term": "Velm", "sounds_like": "VELM", "scope": "universe"]]]
        let inUniverse = try XCTUnwrap(DMToolRules.mergePronunciations(input, into: start, inUniverse: true))
        XCTAssertEqual(inUniverse.saved, 2)
        XCTAssertEqual(inUniverse.list.map(\.sounds), ["KAY", "VELM"])
        // Without a universe, universe entries become the story's own.
        let alone = try XCTUnwrap(DMToolRules.mergePronunciations(input, into: [], inUniverse: false))
        XCTAssertEqual(alone.list.map(\.where_), [.story, .story])
    }

    private func table() -> Party {
        var p = Party()
        p.players = [PartyPlayer(name: "Ana"), PartyPlayer(name: "Bo", character: "Mira")]
        return p
    }

    func testPartyUpdate() {
        var party = table()
        let input: JSON = ["mode": "spotlight", "spotlight": "Mira",
                           "held_decisions": [["player": "Ana", "decision": "Whether to forgive her brother"]],
                           "characters": [["player": "Ana", "character": "Tess", "key": "Tess"]],
                           "profiles": [["player": "Zed", "profile": "?"]]]
        let r = DMToolRules.applyPartyUpdate(input, to: &party)
        XCTAssertTrue(r.changed)
        XCTAssertTrue(r.clearDeclarations)
        XCTAssertEqual(party.mode, .spotlight)
        XCTAssertEqual(party.spotlightID, party.players[1].id)
        XCTAssertEqual(party.players[0].held, ["Whether to forgive her brother"])
        XCTAssertEqual(party.players[0].character, "Tess")
        XCTAssertEqual(party.players[0].characterKey, "tess")
        XCTAssertTrue(r.summary.contains("No player called Zed"))

        let resolved = DMToolRules.applyPartyUpdate(["resolved_decisions": [["player": "Ana", "decision": "forgive her brother"]]], to: &party)
        XCTAssertFalse(resolved.clearDeclarations)
        XCTAssertEqual(party.players[0].held, [])
    }

    func testPlanningRoundAndActivities() throws {
        var party = table()
        let r = DMToolRules.applyPartyUpdate(["mode": "plan", "plan_span": "until the bell",
                                              "activities": [["player": "Mira", "activity": "picking the lock, about 10 minutes"]]], to: &party)
        XCTAssertFalse(r.clearDeclarations)              // a planning round keeps the plans already given
        XCTAssertEqual(party.mode, .plan)
        XCTAssertEqual(party.planSpan, "until the bell")
        XCTAssertEqual(party.players[1].activity, "picking the lock, about 10 minutes")
        XCTAssertTrue(party.header(speaker: nil).contains("covering until the bell"))
        XCTAssertTrue(party.header(speaker: nil).contains("busy with: picking the lock"))

        // Saved before these fields existed: they take their defaults.
        let old = try JSONDecoder().decode(Party.self, from: Data(#"{"players":[{"name":"Ana"}],"mode":"plan"}"#.utf8))
        XCTAssertEqual(old.mode, .plan)
        XCTAssertNil(old.voteLimit)
        XCTAssertEqual(old.players[0].activity, "")

        let back = DMToolRules.applyPartyUpdate(["mode": "narrative", "activities": [["player": "Mira", "activity": ""]]], to: &party)
        XCTAssertTrue(back.clearDeclarations)
        XCTAssertNil(party.planSpan)
        XCTAssertEqual(party.players[1].activity, "")
    }

    func testOnePlayerPartyIsLeftAlone() {
        var party = Party()
        party.players = [PartyPlayer(name: "Ana")]
        let r = DMToolRules.applyPartyUpdate(["mode": "encounter"], to: &party)
        XCTAssertFalse(r.changed)
        XCTAssertEqual(party.mode, .narrative)
    }
}
