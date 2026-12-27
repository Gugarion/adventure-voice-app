import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Apply now's rules: reading the DM's out-of-turn answer, putting its options in place of the turn's, and when the
/// host can use it.
final class ApplyNowTests: XCTestCase {
    private let turn = """
        {narrator} The lantern gutters as Kit reaches the ford. {mira|worried} "Is that smoke?"
        A) Cross the ford
        B) Light the lantern
        C) Call for Mira
        [[scene: Kit at the ford at dusk | shot: wide | focus: kit | cast: | place: ford]]
        """

    func testAnAnswerWithANewSetReplacesTheOptionsAndKeepsTheStory() {
        let reply = "[Kit still has the lantern, so the choices now use it.]\n\nA) Cross with the lantern\nB) Signal Mira\nC) Wait for dawn"
        let r = ApplyNow.reply(reply)
        XCTAssertEqual(r.note, "Kit still has the lantern, so the choices now use it.")
        XCTAssertTrue(r.replacesChoices)

        let text = ApplyNow.turnText(turn, answeredBy: reply)
        let before = TurnParser.parse(turn), after = TurnParser.parse(text)
        XCTAssertEqual(after.body, before.body, "the story text stays")
        XCTAssertEqual(after.scene, before.scene, "and the scene line")
        XCTAssertEqual(after.options.map(\.text), ["Cross with the lantern", "Signal Mira", "Wait for dawn"])
        XCTAssertTrue(text.contains("{mira|worried}"), "the voices keep their tags")
        XCTAssertFalse(text.contains("Light the lantern"))
        XCTAssertFalse(text.contains("Kit still has"), "the note is not part of the story")
    }

    func testAnAnswerWithoutOptionsChangesNothing() {
        let reply = "[Nothing needed to change: Kit gave the lantern to Mira at the inn.]"
        let r = ApplyNow.reply(reply)
        XCTAssertFalse(r.replacesChoices)
        XCTAssertEqual(r.note, "Nothing needed to change: Kit gave the lantern to Mira at the inn.")
        XCTAssertEqual(ApplyNow.turnText(turn, answeredBy: reply), turn)
    }

    func testABrokenSetIsNeitherOptionsNorNote() {
        let reply = "[Fixed.]\nA) Only one\nB) And two"
        let r = ApplyNow.reply(reply)
        XCTAssertFalse(r.replacesChoices)
        XCTAssertEqual(r.note, "Fixed.")
        XCTAssertEqual(ApplyNow.turnText(turn, answeredBy: reply), turn)
    }

    func testALongNoteIsCutAtAWord() {
        let r = ApplyNow.reply("[" + String(repeating: "lantern ", count: 100) + "]")
        XCTAssertLessThanOrEqual(r.note.count, ApplyNow.maxNoteLength)
        XCTAssertTrue(r.note.hasSuffix("lantern..."))
    }

    func testAnEarlierLetteredListStaysInTheStory() {
        let t = "Mira lists the ways across:\nA) the ford, cold and fast\nB) the bridge, guarded\nC) the ferry, slow\nWhat now?\nA) Ford\nB) Bridge\nC) Ferry"
        let out = ApplyNow.withoutChoices(t)
        XCTAssertTrue(out.contains("A) the ford, cold and fast"))
        XCTAssertFalse(out.contains("A) Ford"))
        let replaced = TurnParser.parse(ApplyNow.turnText(t, answeredBy: "[Changed.]\nA) Swim\nB) Wait\nC) Turn back"))
        XCTAssertEqual(replaced.options.map(\.text), ["Swim", "Wait", "Turn back"])
        XCTAssertTrue(replaced.body.contains("the bridge, guarded"))
    }

    func testEachPlayersOwnOptionsAreReplaced() {
        let t = "The wolves circle.\n[[options: kit]]\nA) Swing the lantern\nB) Climb\n[[options: mira]]\nA) Shout\nB) Run\n[[scene: wolves | cast: kit, mira]]"
        let reply = "[Mira has no voice left after the fever.]\n[[options: kit]]\nA) Swing the lantern\nB) Climb\n[[options: mira]]\nA) Wave the torch\nB) Run"
        let parsed = TurnParser.parse(ApplyNow.turnText(t, answeredBy: reply))
        XCTAssertEqual(parsed.playerOptions.map(\.key), ["kit", "mira"])
        XCTAssertEqual(parsed.options(for: ["mira"]).map(\.text), ["Wave the torch", "Run"])
        XCTAssertEqual(parsed.body, "The wolves circle.")
        XCTAssertNotNil(parsed.scene)
    }

    func testACheckInKeepsItsAnswers() {
        let t = "Kit raises the lantern.\n[[your call: kit]] Kit is about to throw it.\nA) Throw it\nB) Keep it"
        XCTAssertEqual(ApplyNow.turnText(t, answeredBy: "[Fixed.]\nA) One\nB) Two\nC) Three"), t)
    }

    func testApplyNowLeavesAQuestionAlone() {
        let question = "[[ask: kit | private | otherwise: you say nothing]] Do you tell her?\nA) Tell her\nB) Not yet"
        let alone = "Kit raises the lantern.\n" + question
        XCTAssertEqual(ApplyNow.turnText(alone, answeredBy: "[Fixed.]\nA) One\nB) Two\nC) Three"), alone)

        let both = alone + "\n[[moment: choice | hidden]]\nA) Ford\nB) Bridge\nC) Camp\n[[scene: a river | cast: kit]]"
        let before = TurnParser.parse(both), after = TurnParser.parse(ApplyNow.turnText(both, answeredBy: "[Fixed.]\nA) One\nB) Two\nC) Three"))
        XCTAssertEqual(after.options.map(\.text), ["One", "Two", "Three"])
        XCTAssertEqual(before.questions.first?.answers.map(\.text), ["Tell her", "Not yet"])
        XCTAssertEqual(after.questions, before.questions)
        XCTAssertEqual(after.moment, MomentLine(kind: .choice, hidden: true))
        XCTAssertEqual(after.body, "Kit raises the lantern.")
        XCTAssertNotNil(after.scene)
    }

    func testNewOptionsNeverBecomeAQuestionsAnswers() {
        let ask = "[[ask: ben]] Who taught you?"
        for text in ["Rain.\nA) Climb\nB) Dig\nC) Wait\n\n" + ask, "Rain.\n" + ask + "\n\nThunder.\n[[options: mira]]\nA) Climb\nB) Dig"] {
            let after = TurnParser.parse(ApplyNow.turnText(text, answeredBy: "[Fixed.]\nA) One\nB) Two\nC) Three"))
            XCTAssertEqual(after.options.map(\.text), ["One", "Two", "Three"], text)
            XCTAssertEqual(after.questions, [AskLine(players: ["ben"], text: "Who taught you?")], text)
            XCTAssertEqual(after.body.contains("Thunder"), text.contains("Thunder"))
        }
    }

    func testApplyingTwiceReplacesTheFirstAnswersOptions() {
        let once = ApplyNow.turnText(turn, answeredBy: "[One.]\nA) One\nB) Two\nC) Three")
        let twice = TurnParser.parse(ApplyNow.turnText(once, answeredBy: "[Two.]\nA) Four\nB) Five\nC) Six"))
        XCTAssertEqual(twice.options.map(\.text), ["Four", "Five", "Six"])
        XCTAssertEqual(twice.body, TurnParser.parse(turn).body)
    }

    func testTheRequestIsRecognised() {
        XCTAssertTrue(ApplyNow.isRequest(DMMessage(.table, [.text(ApplyNow.dmNote(rulesChanged: false))])))
        XCTAssertFalse(ApplyNow.isRequest(DMMessage(.dm, [.text(ApplyNow.dmNote(rulesChanged: false))])))
        XCTAssertFalse(ApplyNow.isRequest(DMMessage(.table, [.said("[[apply now]] me", by: nil)])), "a player's words never pass for it")
        XCTAssertTrue(ApplyNow.dmNote(rulesChanged: true).contains("table rules"))
        XCTAssertFalse(ApplyNow.dmNote(rulesChanged: false).contains("changed the table rules"))
        // The note is the only place that says how the answer to Apply now is written.
        for step in ["DM Vault", "Do not advance the story", "don't end the chapter", "Otherwise write no options", "No scene, no scene line"] {
            XCTAssertTrue(ApplyNow.dmNote(rulesChanged: false).contains(step), step)
        }
    }

    func testWhenItCanBeUsed() {
        func why(waiting: Bool = true, busy: Bool = false, key: Bool = true, started: Bool = true, ended: Bool = false) -> String? {
            ApplyNow.unavailable(waiting: waiting, busy: busy, hasKey: key, started: started, chapterEnded: ended)
        }
        XCTAssertNil(why())
        XCTAssertEqual(why(waiting: false), "Nothing is waiting for the DM.")
        XCTAssertEqual(why(busy: true), "Wait until the DM has finished the turn and it has been read.")
        XCTAssertEqual(why(key: false), "Add your Anthropic API key in Settings first.")
        XCTAssertEqual(why(started: false), "The story hasn't started yet.")
        XCTAssertEqual(why(ended: true), "Begin the next chapter first.")
    }

    func testAnOpenRoundTakesTheNewOptionsAndEveryoneVotesAgain() {
        let kit = UUID(), mira = UUID()
        var c = PartyChoice.start(turn: 3, options: [TurnOption(letter: "A", text: "Cross"), TurnOption(letter: "B", text: "Light"),
                                                     TurnOption(letter: "C", text: "Call")], voters: [kit, mira], limitMinutes: 5, hidden: false)
        c.apply(.add("Sneak around the ford"), by: mira)
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("p-" + mira.uuidString), by: mira)
        c.apply(.react(option: "B", emoji: "😀"), by: kit)
        c.apply(.react(option: "A", emoji: "😀"), by: kit)
        c.apply(.stance(.along), by: kit)
        let ends = c.ends
        let new = c.replacingDMOptions([TurnOption(letter: "A", text: "Cross"), TurnOption(letter: "B", text: "Signal"),
                                        TurnOption(letter: "C", text: "Wait")])
        XCTAssertEqual(new.options.map(\.letter), ["A", "B", "C", "D"])
        XCTAssertEqual(new.options.map(\.text), ["Cross", "Signal", "Wait", "Sneak around the ford"], "a player's own option stays")
        XCTAssertEqual(new.options.last?.author, mira)
        XCTAssertTrue(new.votes.isEmpty, "the same rule as a new option: everyone votes again")
        XCTAssertNil(new.reactions["B"], "reactions on a changed option go")
        XCTAssertEqual(new.reactions["A"]?.count, 1, "an unchanged one keeps them")
        XCTAssertEqual(new.stances, c.stances)
        XCTAssertEqual(new.ends, ends)
        XCTAssertEqual(new.turn, 3)
    }
}
