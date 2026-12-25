import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class MomentTests: XCTestCase {
    private let shared = "The gate shakes.\nA) Hold it\nB) Run\nC) Hide"
    private let own = "The gate shakes.\n[[options: kit]]\nA) Hold it\nB) Run\n[[options: mira]]\nA) Climb\nB) Wait"

    private func party(_ change: (inout Party) -> Void = { _ in }) -> Party {
        var p = Party()
        p.players = [PartyPlayer(name: "Ana", character: "Mira", characterKey: "mira"),
                     PartyPlayer(name: "Ben", character: "Kit Marlow", characterKey: "kit")]
        change(&p)
        return p
    }

    private func read(_ text: String, _ party: Party) -> MomentRules.Reading {
        MomentRules.moment(for: TurnParser.parse(text), at: 7, party: party)
    }

    private func line(_ text: String) -> MomentLine? { TurnParser.parse(text).moment }

    // MARK: Reading the line

    func testTheLineIsReadAndNeverShown() {
        let turn = TurnParser.parse(shared + "\n[[moment: choice | hidden]]\n[[scene: a gate | cast: kit]]")
        XCTAssertEqual(turn.moment, MomentLine(kind: .choice, hidden: true))
        XCTAssertEqual(turn.body, "The gate shakes.")
        XCTAssertEqual(turn.options.map(\.letter), ["A", "B", "C"])
        XCTAssertNotNil(turn.scene)
    }

    func testEveryPartOfTheLine() {
        XCTAssertEqual(line("[[moment: call | player: Ben | quick]]"), MomentLine(kind: .call, players: ["ben"], quick: true))
        XCTAssertEqual(line("[[moment: call | player: {kit}]]"), MomentLine(kind: .call, players: ["kit"]))
        XCTAssertEqual(line("**[[Moment: Everyone | span: the week before the feast]]**"),
                       MomentLine(kind: .everyone, span: "the week before the feast"))
        XCTAssertEqual(line("[[moment: everyone | hidden]]"), MomentLine(kind: .everyone, hidden: true))
    }

    func testPartsThatDoNotFitTheKindAreIgnored() {
        XCTAssertEqual(line("[[moment: call | player: ben | hidden | span: a week]]"), MomentLine(kind: .call, players: ["ben"]))
        XCTAssertEqual(line("[[moment: choice | quick | player: ben | span: a week | loud]]"), MomentLine(kind: .choice))
    }

    func testAnUnknownKindIsStillAMomentLine() {
        let turn = TurnParser.parse(shared + "\n[[moment: duel]]")
        XCTAssertEqual(turn.moment, MomentLine(kind: nil))
        XCTAssertEqual(turn.body, "The gate shakes.")
    }

    func testOnlyTheFirstLineCountsAndNoneIsShown() {
        let turn = TurnParser.parse("[[moment: everyone]]\nThe gate shakes.\n[[moment: choice]]")
        XCTAssertEqual(turn.moment?.kind, .everyone)
        XCTAssertEqual(turn.body, "The gate shakes.")
    }

    func testALineWithoutClosingBracketsEndsWithItsLine() {
        let turn = TurnParser.parse("The gate shakes.\n[[moment: everyone\nIt holds.")
        XCTAssertEqual(turn.moment?.kind, .everyone)
        XCTAssertEqual(turn.body, "The gate shakes.\nIt holds.")
    }

    func testATurnWithoutTheLineReadsAsBefore() {
        for text in [shared, own, "[[scene: a gate | cast: kit]]", "Only story, with [brackets] and [[unknown: marker]] in it."] {
            let turn = TurnParser.parse(text)
            XCTAssertNil(turn.moment)
            XCTAssertEqual(turn.questions, [])
            XCTAssertEqual(TurnAsides(text).story, text)
            XCTAssertEqual(TurnAsides(text).lines.map(\.text), text.components(separatedBy: "\n"))
        }
    }

    // MARK: What it asks of the table

    func testATurnWithoutALine() {
        XCTAssertEqual(read(shared, party()).moment, Moment(turn: 7, kind: .choice))
        XCTAssertNil(read(shared, party()).note)
        XCTAssertEqual(read(own, party()).moment, Moment(turn: 7, kind: .everyone, changed: MomentRules.noLine))
        XCTAssertEqual(read(own, party()).note, MomentRules.noLine)
        XCTAssertEqual(read("The gate shakes.", party()), MomentRules.Reading())
    }

    func testAChoice() {
        XCTAssertEqual(read(shared + "\n[[moment: choice]]", party()).moment, Moment(turn: 7, kind: .choice))
        let everyone = read(own + "\n[[moment: choice]]", party())
        XCTAssertEqual(everyone.moment, Moment(turn: 7, kind: .everyone, changed: MomentRules.nothingShared))
        XCTAssertEqual(everyone.note, MomentRules.nothingShared)
        XCTAssertEqual(read("The gate shakes.\n[[moment: choice]]", party()), MomentRules.Reading())
    }

    func testEveryoneActsAlsoWithoutOptions() {
        for text in [shared, own, "The gate shakes."] {
            let reading = read(text + "\n[[moment: everyone | span: a week]]", party())
            XCTAssertEqual(reading.moment, Moment(turn: 7, kind: .everyone, span: "a week"), text)
            XCTAssertNil(reading.note)
        }
    }

    func testACallGoesToItsPlayer() {
        let table = party()
        for key in ["kit", "Ben", "Kit Marlow"] {
            let reading = read(shared + "\n[[moment: call | player: \(key) | quick]]", table)
            XCTAssertEqual(reading.moment, Moment(turn: 7, kind: .call), key)
            XCTAssertEqual(reading.player, table.players[1].id)
            XCTAssertTrue(reading.quick)
            XCTAssertNil(reading.note)
        }
        XCTAssertEqual(read(own + "\n[[moment: call | player: mira]]", table).player, table.players[0].id)
    }

    func testACallForSomeoneWhoIsNotHereGoesToTheTable() {
        let away = party { $0.players[1].present = false }
        let gone = read(shared + "\n[[moment: call | player: kit]]", away)
        XCTAssertEqual(gone.moment?.kind, .choice)
        XCTAssertNil(gone.player)
        XCTAssertEqual(gone.note, "Ben is away, so it wasn't Ben's call: the table voted.")
        XCTAssertEqual(gone.moment?.changed, gone.note)

        let ownTime = party { $0.players[1].ownTime = true }
        XCTAssertEqual(read(shared + "\n[[moment: call | player: kit]]", ownTime).note,
                       "Ben plays on their own time, so it wasn't Ben's call: the table voted.")

        let blocks = read(own + "\n[[moment: call | player: kit]]", away)
        XCTAssertEqual(blocks.moment, Moment(turn: 7, kind: .everyone, changed: MomentRules.nothingShared))
    }

    func testACallNeedsOptions() {
        XCTAssertEqual(read("The gate shakes.\n[[moment: call | player: kit]]", party()), MomentRules.Reading(note: MomentRules.callNeedsOptions))
        let away = party { $0.players[1].present = false }
        XCTAssertEqual(read("The gate shakes.\n[[moment: call | player: kit]]", away), MomentRules.Reading(note: MomentRules.callNeedsOptions))
    }

    func testALineThatCannotBeReadLeavesTheTableAVote() {
        for bad in ["[[moment: duel]]", "[[moment]]", "[[moment: call]]", "[[moment: call | player: zed]]", "[[moment: call | player: kit, mira]]"] {
            let reading = read(shared + "\n" + bad, party())
            XCTAssertEqual(reading.moment, Moment(turn: 7, kind: .choice, changed: MomentRules.unreadable), bad)
            XCTAssertNil(reading.player, bad)
            XCTAssertEqual(read(own + "\n" + bad, party()).moment?.kind, .everyone, bad)
            XCTAssertEqual(read("The gate shakes.\n" + bad, party()),
                           MomentRules.Reading(note: "That moment line couldn't be read."), bad)
        }
    }

    func testAloneThereIsNoMoment() {
        let solo = party { $0.players.removeLast() }
        for text in [shared, own, shared + "\n[[moment: call | player: zed]]", shared + "\n[[moment: everyone]]"] {
            XCTAssertEqual(read(text, solo), MomentRules.Reading(), text)
            XCTAssertEqual(read(text, Party()), MomentRules.Reading(), text)
        }
    }

    // MARK: Hidden

    func testTheTableRuleDecidesWhatIsHidden() {
        let cases: [(HiddenRule, Bool, Bool)] = [(.never, false, false), (.storyteller, true, false), (.always, true, true)]
        for (rule, asked, unasked) in cases {
            let table = party { $0.hiddenRule = rule }
            for kind in ["choice", "everyone"] {
                XCTAssertEqual(read(shared + "\n[[moment: \(kind) | hidden]]", table).moment?.hidden, asked, "\(rule) \(kind)")
                XCTAssertEqual(read(shared + "\n[[moment: \(kind)]]", table).moment?.hidden, unasked, "\(rule) \(kind)")
            }
            XCTAssertEqual(read(shared, table).moment?.hidden, unasked, "\(rule)")
            XCTAssertEqual(read(own, table).moment?.hidden, unasked, "\(rule)")
            XCTAssertEqual(read(shared + "\n[[moment: call | player: kit | hidden]]", table).moment?.hidden, false, "\(rule)")
        }
    }

    func testTheOldSwitchStillCounts() {
        XCTAssertEqual(party().whenHidden, .storyteller)
        XCTAssertEqual(party { $0.hiddenVotes = true }.whenHidden, .always)
        XCTAssertEqual(party { $0.hiddenVotes = true; $0.hiddenRule = .never }.whenHidden, .never)
    }

    func testAHiddenMoveShowsOnlyToWhoMadeItUntilTheRoundCloses() {
        let ana = UUID(), ben = UUID()
        let open = Moment(turn: 1, kind: .choice), hidden = Moment(turn: 1, kind: .choice, hidden: true)
        XCTAssertTrue(MomentRules.shows(moveOf: ana, to: ben, in: open, closed: false))
        XCTAssertFalse(MomentRules.shows(moveOf: ana, to: ben, in: hidden, closed: false))
        XCTAssertFalse(MomentRules.shows(moveOf: ana, to: nil, in: hidden, closed: false))
        XCTAssertTrue(MomentRules.shows(moveOf: ana, to: ana, in: hidden, closed: false))
        XCTAssertTrue(MomentRules.shows(moveOf: ana, to: ben, in: hidden, closed: true))
    }

    // MARK: Around it

    func testWhichMomentsLeaveTheTableItsOptions() {
        XCTAssertTrue(TurnParser.parse(shared).offersTheTable)
        XCTAssertTrue(TurnParser.parse(shared + "\n[[moment: choice]]").offersTheTable)
        XCTAssertTrue(TurnParser.parse(shared + "\n[[moment: duel]]").offersTheTable)
        XCTAssertTrue(TurnParser.parse(shared + "\n[[moment: call | player: kit]]").offersTheTable)
        XCTAssertFalse(TurnParser.parse(shared + "\n[[moment: call | player: kit | quick]]").offersTheTable)
        XCTAssertFalse(TurnParser.parse(shared + "\n[[moment: everyone]]").offersTheTable)
    }

    func testTheLineIsNeverReadAloud() {
        let turn = "[[moment: choice | hidden]]\n" + shared
        XCTAssertEqual(AsideFilter.all(turn, by: 1).trimmingCharacters(in: .newlines), shared)
        XCTAssertFalse(TurnParser.spoken(turn, keys: []).contains("moment"))
        XCTAssertFalse(TurnParser.spoken("The gate shakes. [[mom", keys: [], whole: false).contains("mom"))
    }

    func testAPartyKeepsItsMomentAndReadsAnOlderOne() throws {
        var table = party()
        table.moment = Moment(turn: 3, kind: .everyone, hidden: true, span: "a week", changed: "Why")
        table.hiddenRule = .never
        table.questions = [AskedQuestion(chapter: 1, turn: 3, asked: [table.players[0].id], text: "Do you tell them?",
                                         replies: [table.players[0].id.uuidString: .words("No.")])]
        let data = try JSONEncoder().encode(table)
        let back = try JSONDecoder().decode(Party.self, from: data)
        XCTAssertEqual(back.moment, table.moment)
        XCTAssertEqual(back.hiddenRule, .never)
        XCTAssertEqual(back.questions, table.questions)

        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["moment", "hiddenRule", "questions"] { old[key] = nil }
        let older = try JSONDecoder().decode(Party.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(older.moment)
        XCTAssertNil(older.hiddenRule)
        XCTAssertEqual(older.questions, [])

        old["moment"] = ["kind": "duel"] as [String: Any]
        old["hiddenRule"] = "sometimes"
        old["questions"] = "none"
        let odd = try JSONDecoder().decode(Party.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(odd.moment)
        XCTAssertNil(odd.hiddenRule)
        XCTAssertEqual(odd.questions, [])
        XCTAssertEqual(odd.players.count, 2)
    }
}

extension AsideFilter {
    /// The whole turn fed in pieces, as it streams in. A piece may end inside a Windows line end.
    static func all(_ text: String, by size: Int) -> String {
        var filter = AsideFilter(), out = "", rest = Substring(text).unicodeScalars
        while !rest.isEmpty {
            out += filter.feed(String(rest.prefix(size)))
            rest = rest.dropFirst(size)
        }
        return out + filter.finish()
    }
}
