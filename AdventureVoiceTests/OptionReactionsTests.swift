import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Emoji left on a turn's options outside a vote: kept with the turn for players who weren't here.
final class OptionReactionsTests: XCTestCase {
    let ana = UUID(), ben = UUID()
    let options = [(letter: "A", text: "Run"), (letter: "B", text: "Hide")]

    func testReactionsStayWithTheirTurnAndOption() {
        var r = OptionReactions()
        let stamp = OptionReactions.stamp(options)
        XCTAssertTrue(r.react(turn: 4, stamp: stamp, letter: "A", emoji: "😂", by: ana))
        XCTAssertTrue(r.react(turn: 4, stamp: stamp, letter: "A", emoji: "😂", by: ana))        // a second tap shows once
        XCTAssertTrue(r.react(turn: 4, stamp: stamp, letter: "B", emoji: " 🙄 ", by: ben))
        XCTAssertFalse(r.react(turn: 4, stamp: stamp, letter: "A", emoji: "", by: ben))
        XCTAssertFalse(r.react(turn: 4, stamp: stamp, letter: "A", emoji: "lol", by: ben))

        let flat = r.flat
        XCTAssertEqual(OptionReactions.by(flat, turn: 4, letter: "A").map(\.emoji), ["😂"])
        XCTAssertEqual(OptionReactions.by(flat, turn: 4, letter: "A").first?.player, ana.uuidString)
        XCTAssertEqual(OptionReactions.by(flat, turn: 4, letter: "B").map(\.emoji), ["🙄"])
        XCTAssertEqual(OptionReactions.letters(flat, turn: 4), ["A", "B"])
        XCTAssertTrue(OptionReactions.letters(flat, turn: 40).isEmpty)                         // "4:" isn't "40:"
        XCTAssertTrue(OptionReactions.by(flat, turn: 5, letter: "A").isEmpty)
    }

    func testOnePlayerCantFloodAnOption() {
        var r = OptionReactions()
        for _ in 0..<OptionReactions.perPlayer { XCTAssertTrue(r.react(turn: 1, stamp: "s", letter: "A", emoji: "🔥", by: ana)) }
        XCTAssertFalse(r.react(turn: 1, stamp: "s", letter: "A", emoji: "🔥", by: ana))
        XCTAssertTrue(r.react(turn: 1, stamp: "s", letter: "A", emoji: "🔥", by: ben))
    }

    /// A turn's number is used again after a take-back: reactions never land on different options.
    func testATurnWithDifferentOptionsStartsClean() {
        var r = OptionReactions()
        let old = OptionReactions.stamp(options)
        let new = OptionReactions.stamp([(letter: "A", text: "Fight"), (letter: "B", text: "Hide")])
        XCTAssertNotEqual(old, new)
        XCTAssertEqual(old, OptionReactions.stamp(options))
        _ = r.react(turn: 4, stamp: old, letter: "A", emoji: "😂", by: ana)
        _ = r.react(turn: 4, stamp: new, letter: "B", emoji: "😱", by: ben)
        XCTAssertEqual(OptionReactions.letters(r.flat, turn: 4), ["B"])
    }

    func testReactionsOnTurnsThatAreGoneAreDropped() {
        var r = OptionReactions()
        _ = r.react(turn: 2, stamp: "two", letter: "A", emoji: "😂", by: ana)
        _ = r.react(turn: 4, stamp: "four", letter: "A", emoji: "😂", by: ana)
        _ = r.react(turn: 6, stamp: "six", letter: "A", emoji: "😂", by: ana)
        XCTAssertTrue(r.keep([2: "two", 4: "changed"]))                 // 4 has other options now, 6 was taken back
        XCTAssertEqual(Array(r.turns.keys), ["2"])
        XCTAssertFalse(r.keep([2: "two"]))
    }

    /// When a vote opens on the turn after all, what was left on its options moves into the vote.
    func testAVoteTakesTheReactionsAlong() {
        var r = OptionReactions()
        _ = r.react(turn: 4, stamp: "s", letter: "A", emoji: "😂", by: ana)
        XCTAssertTrue(r.take(turn: 4, stamp: "other").isEmpty)
        _ = r.react(turn: 4, stamp: "s", letter: "A", emoji: "😂", by: ana)
        XCTAssertEqual(r.take(turn: 4, stamp: "s"), ["A": [ana.uuidString + "|😂"]])
        XCTAssertTrue(r.isEmpty)
    }

    func testAnyPlayerCanReactWhoeverElseIsHere() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let id = party.players[1].id
        for live in [true, false] {                                      // live or on their own time, vote or no vote
            XCTAssertEqual(TableMoveRules.action(for: .reactOption(turn: 4, letter: "A", emoji: " 😂"), player: id, live: live, party: party),
                           .reactOption(id, turn: 4, letter: "A", emoji: "😂"))
        }
        XCTAssertEqual(TableMoveRules.action(for: .reactOption(turn: 4, letter: "A", emoji: "haha"), player: id, live: true, party: party), .none)
        party.players.removeLast()                                       // a story played alone has no reactions
        XCTAssertEqual(TableMoveRules.action(for: .reactOption(turn: 4, letter: "A", emoji: "😂"), player: party.players[0].id, live: true, party: party), .none)
    }

    func testOlderSavedPartiesLoadWithoutAny() throws {
        let saved = try JSONEncoder().encode(Party())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        json["optionReactions"] = nil
        let party = try JSONDecoder().decode(Party.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(party.optionReactions.isEmpty)
    }
}
