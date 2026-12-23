import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Stepping a story back: always linear, keeps the table's own settings. Names are made up.
final class RewindRulesTests: XCTestCase {
    private func table() -> Party {
        var p = Party()
        p.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana", character: "Tess"), PartyPlayer(name: "Bo")]
        return p
    }

    func testPartyGoesBackButTheTableStays() {
        var saved = table()
        saved.players[1].profile = "careful"
        saved.players[1].turns = 3
        saved.players[1].activity = "picking the lock"
        saved.notes = ["Ana is back."]

        var now = saved
        now.players[1].profile = "reckless"
        now.players[1].turns = 4
        now.players[1].activity = ""
        now.players[1].present = false             // stepped away since: still away after the undo
        now.players[1].dials = ["gore": 0]          // their own limits stay
        now.turnHours = 12                          // the host's settings stay
        now.ceiling = ["horror": 1]
        now.players.append(PartyPlayer(name: "Cy"))  // joined since: stays at the table
        now.skipVote = SkipVote(voters: [now.players[0].id])
        now.notes = ["Cy just joined the table."]

        let back = RewindRules.mergeParty(current: now, saved: saved)
        XCTAssertEqual(back.players.map(\.name), ["Host", "Ana", "Bo", "Cy"])
        XCTAssertEqual(back.players[1].profile, "careful")
        XCTAssertEqual(back.players[1].turns, 3)
        XCTAssertEqual(back.players[1].activity, "picking the lock")
        XCTAssertFalse(back.players[1].present)
        XCTAssertEqual(back.players[1].dials, ["gore": 0])
        XCTAssertEqual(back.turnHours, 12)
        XCTAssertEqual(back.ceiling, ["horror": 1])
        XCTAssertNil(back.skipVote)
        XCTAssertEqual(back.notes, ["Ana is back.", "Cy just joined the table."])
    }

    func testSomeoneGoneSinceGetsAGoodbyeOnlyIfTheDMKnowsThem() {
        let saved = table()
        var now = saved
        let ana = now.players.remove(at: 1)
        XCTAssertEqual(RewindRules.mergeParty(current: now, saved: saved).notes, [Party.goodbye(ana)])
        now.notes = [Party.goodbye(ana)]                      // still waiting: said once
        XCTAssertEqual(RewindRules.mergeParty(current: now, saved: saved).notes, [Party.goodbye(ana)])
        var arriving = saved
        arriving.notes = ["Ana just joined the table, playing Tess.", "Bo is back."]
        XCTAssertEqual(RewindRules.mergeParty(current: now, saved: arriving).notes, ["Bo is back."])
        var before = saved
        before.players.remove(at: 1)                          // back to before she came
        XCTAssertEqual(RewindRules.mergeParty(current: now, saved: before).notes, [])
    }

    func testALateJoinersNotesGoOrChangeNameWithThem() {
        var draft = CharacterDraft()
        draft.name = "Tess"
        draft.summary = "a ferryman"
        let entrance = LobbyRules.lateJoinerNote(draft, player: "Ana")
        var p = table()
        p.notes = ["Ana just joined the table and is making a character.", entrance, "Bo is back."]
        p.renameArrival("Ana", to: "Anna")
        XCTAssertTrue(p.notes[0].hasPrefix("Anna just joined the table"))
        XCTAssertTrue(p.notes[1].hasPrefix("Anna plays Tess"))
        XCTAssertTrue(p.dropArrival(of: "Anna"))
        XCTAssertEqual(p.notes, ["Bo is back."])
        p.notes = [entrance]                                  // the DM already heard they came: a goodbye is due
        XCTAssertFalse(p.dropArrival(of: "Ana"))
        XCTAssertEqual(p.notes, [])
    }

    func testUndoDuringAPlanningRoundEndsIt() {
        let saved = table()
        var now = saved
        now.mode = .plan
        now.planSpan = "the next ten minutes"
        let back = RewindRules.mergeParty(current: now, saved: saved)
        XCTAssertEqual(back.mode, .narrative)
        XCTAssertNil(back.planSpan)
    }

    func testKeepsTheNewestFifty() {
        let (kept, dropped) = RewindRules.prune(Array(1...53))
        XCTAssertEqual(kept.count, 50)
        XCTAssertEqual(kept.first, 4)
        XCTAssertEqual(dropped, [1, 2, 3])
        XCTAssertEqual(RewindRules.prune([1, 2]).kept, [1, 2])
    }

    func testConversationMustStillMatch() {
        let chapter: [DMMessage] = [.table("Begin Chapter 2"), DMMessage(.dm, [.text("The ship lists.")]),
                                    DMMessage(.table, [.said("A) Climb", by: nil)]), DMMessage(.dm, [.text("You climb.")])]
        let digest = RewindRules.digest(chapter[1])
        XCTAssertTrue(RewindRules.matches(chapter, count: 2, lastDigest: digest))
        XCTAssertTrue(RewindRules.matches(chapter, count: 0, lastDigest: nil))
        XCTAssertFalse(RewindRules.matches(chapter, count: 3, lastDigest: digest))     // a different message there now
        XCTAssertFalse(RewindRules.matches(Array(chapter.prefix(1)), count: 2, lastDigest: digest))   // shorter than it was
    }

    func testAPointMadeBeforeTwoPointOhStillMatchesItsChapter() {
        // Before 2.0 a chapter was saved in Anthropic's shape, and restore points fingerprinted those messages.
        let older: [JSON] = [["role": "user", "content": "Begin Chapter 2"],
                             ["role": "assistant", "content": .array([["type": "text", "text": "The ship lists."]])]]
        let now = older.compactMap(ClaudeWire.storedMessage)
        let digest = RewindRules.digest(older[1])
        XCTAssertFalse(RewindRules.matches(now, count: 2, lastDigest: digest), "the new shape fingerprints differently")
        XCTAssertTrue(RewindRules.matches(now, count: 2, lastDigest: digest, older: older, read: ClaudeWire.storedMessage))
        var changed = now
        changed[1] = DMMessage(.dm, [.text("The ship rights itself.")])
        XCTAssertFalse(RewindRules.matches(changed, count: 2, lastDigest: digest, older: older, read: ClaudeWire.storedMessage),
                       "only when the conversation still holds that message")
    }

    func testSavedStateRoundTrips() throws {
        var party = table()
        party.mode = .spotlight
        party.players[2].held = ["Whether to take the oath"]
        let prons = [Pronunciation(term: "Varrow", sounds: "VAR-oh", ipa: nil, scope: .story)]
        let e = JSONEncoder(), d = JSONDecoder()
        XCTAssertEqual(try d.decode(Party.self, from: e.encode(party)), party)
        XCTAssertEqual(try d.decode([Pronunciation].self, from: e.encode(prons)).map(\.term), ["Varrow"])
        XCTAssertEqual(RewindRules.digest("same"), RewindRules.digest("same"))
        XCTAssertNotEqual(RewindRules.digest("one"), RewindRules.digest("two"))
    }

    func testLabels() {
        XCTAssertEqual(RewindRules.label("We unlock the cabinet\nquietly", speaker: "Ana (Tess)"), "Ana (Tess): We unlock the cabinet")
        XCTAssertEqual(RewindRules.label(String(repeating: "a", count: 100), speaker: nil).count, 80)
    }
}
