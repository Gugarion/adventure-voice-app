import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The choices show as buttons and nowhere else, and a note to the host stands beside the story, not in it.
/// Everything here is made up for the tests.
final class ChoiceListTests: XCTestCase {
    let scene = "Two nights later the harbour lights come up out of the fog."
    let list = "A) Stay with the boat while Ivo looks around\nB) Go ashore with Ivo to find the clerk\nC) Slip ashore alone with your hood up"
    let note = "[Note for the host: the shared looks for two peoples name a trait their members differ in. Only you can fix this, in the Looks screen of the app.]"

    private func texts(_ t: ParsedTurn) -> [String] { t.options.map(\.text) }

    /// The turn as it came in: the choices, a note to the host, and the choices once more.
    func testChoicesSaidAgainAfterANoteShowOnce() {
        let text = "\(scene)\n\n\(list)\n\n\(note)\n\n\(list)\n[[scene: a harbour in fog | cast: ivo | place: quay]]"
        let t = TurnParser.parse(text)
        XCTAssertEqual(t.body, scene)
        XCTAssertEqual(t.options.map(\.letter), ["A", "B", "C"])
        XCTAssertEqual(t.options.first?.text, "Stay with the boat while Ivo looks around")
        XCTAssertEqual(t.hostNotes, ["The shared looks for two peoples name a trait their members differ in. Only you can fix this, in the Looks screen of the app."])
        let without = ApplyNow.withoutChoices(text)
        XCTAssertFalse(without.contains("ashore"))
        XCTAssertTrue(without.contains("[[scene:"))
    }

    func testReworded() {
        let again = "A) Stay aboard and guard the boat\nB) Go with Ivo to the clerk\nC) Go alone, hooded"
        for between in [note, "[Deception 13 against 11: they believe you.]", "[The tide turns at dawn,\nso there is time.]"] {
            let t = TurnParser.parse("\(scene)\n\n\(list)\n\n\(between)\n\n\(again)")
            XCTAssertFalse(t.body.contains("ashore"), t.body)
            XCTAssertEqual(texts(t).last, "Go alone, hooded")
        }
    }

    func testABracketedResultStaysInTheText() {
        let t = TurnParser.parse("\(scene)\n[Deception 13 against 11: they believe you.]\n\n\(list)")
        XCTAssertEqual(t.body, scene + "\n[Deception 13 against 11: they believe you.]")
        XCTAssertTrue(t.hostNotes.isEmpty)
    }

    func testTheListInOtherShapes() {
        let words = ["Stay with the boat", "Find the clerk", "Slip ashore alone"]
        let shapes: [(Int, String) -> String] = [
            { "\($0 + 1). \($1)" }, { "\($0 + 1)) \($1)" }, { "**\($0 + 1).** \($1)" }, { "- \($0 + 1). \($1)" },
            { "\(["a", "b", "c"][$0])) \($1)" }, { "**\(["a", "b", "c"][$0])) \($1)**" }, { "- \($1)" }, { "• **\($1)**" },
            { "- **\(["A", "B", "C"][$0]))** \($1)" }, { "Option \($0 + 1): \($1)" },
        ]
        let clean = "A) \(words[0])\nB) \(words[1])\nC) \(words[2])"
        for shape in shapes {
            let list = words.enumerated().map { shape($0.offset, $0.element) }.joined(separator: "\n")
            let alone = TurnParser.parse("\(scene)\n\nWhat do you do?\n\(list)\n[[scene: a harbour | cast: ]]")
            XCTAssertEqual(alone.body, scene + "\n\nWhat do you do?", list)
            XCTAssertEqual(texts(alone), words, list)
            XCTAssertEqual(alone.options.map(\.letter), ["A", "B", "C"], list)
            let both = TurnParser.parse("\(scene)\n\nWhat do you do?\n\(list)\n\n\(clean)")
            XCTAssertEqual(both.body, scene + "\n\nWhat do you do?", list)
            XCTAssertEqual(texts(both), words, list)
        }
    }

    func testAFourthChoiceIsAButtonToo() {
        let t = TurnParser.parse("\(scene)\n\(list)\nD) Wait for dawn")
        XCTAssertEqual(t.options.map(\.letter), ["A", "B", "C", "D"])
        XCTAssertEqual(t.body, scene)
    }

    func testListsInTheStoryStay() {
        let letter = "The letter reads:\n1. Bring the lamp.\n2. Tell nobody.\n3. Burn this."
        XCTAssertEqual(TurnParser.parse("\(letter)\n\nIvo folds it away.\n\n\(list)").body, letter + "\n\nIvo folds it away.")
        XCTAssertEqual(TurnParser.parse("\(letter)\n\n\(list)").body, letter)
        XCTAssertEqual(TurnParser.parse(letter).body, letter, "it ends the turn, and still it isn't put to the players")
        XCTAssertTrue(TurnParser.parse(letter).options.isEmpty)
        let menu = "Chalked on the board:\n- Eel pie\n- Black bread\n- Small beer"
        XCTAssertEqual(TurnParser.parse("\(menu)\n\n\(list)").body, menu)
        XCTAssertEqual(TurnParser.parse(menu).body, menu)
        let riddle = "Three doors, three names:\na) The one who waits\nb) The one who lies\nc) The one who drowned"
        XCTAssertEqual(TurnParser.parse("\(riddle)\n\nThe lock clicks.\n\(list)").body, riddle + "\n\nThe lock clicks.")
        let mid = "1. The first bell.\n2. The second.\n\nThen nothing."
        XCTAssertEqual(TurnParser.parse(mid).body, mid)
    }

    /// Told to "you", and still not put to the players: nothing moves and nothing gets lost.
    func testListsThatAskNothingStayWhole() {
        let letter = "You unfold the letter. It reads:\n1. Bring the lamp.\n2. Tell nobody.\n3. Burn this."
        let hero = "Before we begin, tell me about your hero:\n1. What is their name?\n2. What do they want?"
        let recap = "Here is where things stand.\n1. Mira holds the key.\n2. The inn burned down."
        for text in [letter, hero, recap] {
            XCTAssertEqual(TurnParser.parse(text).body, text)
            XCTAssertTrue(TurnParser.parse(text).options.isEmpty, text)
            XCTAssertEqual(ApplyNow.withoutChoices(text), text)
        }
        XCTAssertEqual(TurnParser.parse("[\(recap)]").body, recap)
        let roll = "[Insight 14 against 11: a clerk's hand.]"
        XCTAssertEqual(TurnParser.parse("\(letter)\n\n\(roll)\n\n\(list)").body, "\(letter)\n\n\(roll)")
        XCTAssertTrue(TurnParser.parse(ChoiceList.joined(letter, "Ivo nods.\n\(list)")).body.hasPrefix(letter))
    }

    func testAnAnswerToApplyNowKeepsItsList() {
        let r = ApplyNow.reply("[Done. Is this what you meant?\n1. Mira's hair is red now.\n2. The inn is the Heron.\n3. The storm came last night.]")
        XCTAssertFalse(r.replacesChoices)
        XCTAssertTrue(r.note.contains("the Heron"))
        let h = ApplyNow.reply("[Done.]\n[Note for the host: check Looks.]")
        XCTAssertEqual(h.note, "Done.")
        XCTAssertEqual(h.hostNotes, ["Check Looks."])
    }

    func testANoteLeftOpenLeavesTheChoices() {
        let t = TurnParser.parse("\(scene)\n[Note for the host: check Looks.\n\(list)\n[[scene: fog | cast: ]]")
        XCTAssertEqual(t.hostNotes, ["Check Looks."])
        XCTAssertEqual(t.options.count, 3)
        XCTAssertNotNil(t.scene)
        XCTAssertEqual(t.body, scene)
    }

    func testOnlyTheTablesOwnListWithoutOtherChoices() {
        let t = TurnParser.parse("Go.\n[[options: mira]]\nA) Cut the rope\nB) Hide\n[[scene: x | cast: ]]\nThe list says\n1. Rope\n2. Oil")
        XCTAssertTrue(t.options.isEmpty)
        XCTAssertTrue(t.body.contains("1. Rope"))
    }

    // MARK: A tool call in the middle

    func testAToolCallInTheMiddle() {
        let later = "The clerk is already on the quay, waving.\n\nA) Wave back\nB) Hide below\nC) Cast off"
        let t = TurnParser.parse(ChoiceList.joined("\(scene)\n\n\(list)\n[[scene: fog | cast: ]]", later))
        XCTAssertFalse(t.body.contains("ashore"))
        XCTAssertTrue(t.body.hasPrefix(scene))
        XCTAssertTrue(t.body.hasSuffix("waving."))
        XCTAssertEqual(texts(t), ["Wave back", "Hide below", "Cast off"])
        XCTAssertEqual(texts(TurnParser.parse(ChoiceList.joined("\(scene)\n\(list)", "Fog again."))).count, 3, "nothing new to choose from")
        let board = "The board lists:\nA) Rats in the cellar\nB) A lost ring\nC) Night watch"
        XCTAssertTrue(TurnParser.parse(ChoiceList.joined(board, later)).body.contains("A lost ring"))
    }

    // MARK: Notes to the host

    func testOnlyNotesToTheHostGo() {
        for n in ["[Note for the host: check Looks.]", "[**Note to the host:** check Looks.]", "[[Note for the host: check Looks.]]",
                  "[Host note: check Looks.]", "[App note - check Looks.]"] {
            for text in ["\(n)\n\n\(scene)\n\(list)", "\(scene)\n\n\(n)\n\n\(list)", "\(scene)\n\(list)\n\n\(n)"] {
                let t = TurnParser.parse(text)
                XCTAssertEqual(t.body, scene, text)
                XCTAssertEqual(t.hostNotes, ["Check Looks."], text)
                XCTAssertEqual(t.options.count, 3, text)
                XCTAssertFalse(TurnParser.spoken(text, keys: []).contains("Looks"), text)
                var filter = AsideFilter()
                let told = text.map { filter.feed(String($0)) }.joined() + filter.finish()
                XCTAssertFalse(told.contains("Looks") || told.lowercased().contains("note"), told)
            }
        }
        for s in ["[Note to the host of the inn: two beds.]", "[The host bows.]", "[Notes of a flute drift over.]"] {
            let t = TurnParser.parse("\(scene)\n\(s)")
            XCTAssertEqual(t.body, "\(scene)\n\(s)")
            XCTAssertTrue(t.hostNotes.isEmpty)
        }
        XCTAssertEqual(TurnParser.parse("Rain.\n[Note for the host: check Looks.\n\nThunder.").body, "Rain.\n\nThunder.", "left open, it ends with its paragraph")
    }

    // MARK: While it streams

    func testNothingFlashesByWhileItStreams() {
        let text = "\(scene)\n\n\(list)\n\n\(note)\n\n\(list)"
        for n in stride(from: scene.count + 5, through: text.count, by: 1) {
            let body = TurnParser.live(String(text.prefix(n))).body
            XCTAssertFalse(body.contains("ashore") || body.contains("Stay with") || body.contains("Note") || body.contains("host"), body)
        }
    }

    func testAListWrittenTwiceIsReadOnce() {
        var heard = HeardChoices()
        XCTAssertEqual(list.components(separatedBy: "\n").map { heard.isRepeat($0) }, [false, false, false])
        XCTAssertFalse(heard.isRepeat("The fog thickens."))
        XCTAssertEqual(list.components(separatedBy: "\n").map { heard.isRepeat($0) }, [true, true, true])
        XCTAssertTrue(heard.isRepeat("2. Go ashore with Ivo to find the clerk"))
        XCTAssertFalse(heard.isRepeat("A) Burn the boat"))
        XCTAssertTrue(["C", "2", "2.", "- ", "**1", "Opt", "D) Wait"].allSatisfy(ChoiceList.mayBeMark))
        XCTAssertFalse(["The", "He runs", "3 men", "a man", "*Run*"].contains(where: ChoiceList.mayBeMark))
        var bullets = HeardChoices()
        XCTAssertEqual(["- Stay", "- Go", "- Hide", "", "A) Stay", "B) Go", "C) Hide"].map { bullets.isRepeat($0) },
                       [false, false, false, false, true, true, true])
        XCTAssertTrue(bullets.goesOn("D) Wait for dawn"))
        XCTAssertEqual(ChoiceList.spoken("D) Wait for dawn"), "D. Wait for dawn")
        var alike = HeardChoices()
        XCTAssertFalse(alike.isRepeat("A) Ask Mara about the brass key"))
        XCTAssertFalse(alike.isRepeat("B) Ask Ivo about the brass key"), "two choices of one list")
    }

    func testAListWordedAnewRightAfterItIsReadOnce() {
        let first = ["A) Ask the ferryman for passage across", "B) Search the old boathouse", "C) Wait until the tide turns"]
        let anew = ["A) Pay the ferryman", "B) Break into the boathouse at dusk", "C) Sit out the tide by the fire", "D) Swim"]
        func read(_ lines: [String]) -> [Bool] {
            var heard = HeardChoices()
            return lines.map { heard.isRepeat($0) }
        }
        XCTAssertEqual(read(first + ["", ""] + anew).suffix(4), [true, true, true, false], "the note itself is already gone here")
        XCTAssertEqual(read(first + ["[A word out of character,", "over two lines.]"] + anew).suffix(4), [true, true, true, false])
        XCTAssertEqual(read(first + ["The ferry leaves without you."] + anew).suffix(4), [false, false, false, false], "the story went on")
        XCTAssertEqual(read(first + ["", "A) Burn the bridge", "B) Hide", "C) Sing"]).suffix(3), [false, false, false], "other choices")
        XCTAssertEqual(read(["A) Ask the ferryman for passage", "B) Ask the ferryman about the old boathouse", "C) Wait"]), [false, false, false])
        XCTAssertEqual(read(first + ["{narrator} [A word out of character.]"] + anew).suffix(4), [true, true, true, false], "a note after a tag")
        XCTAssertEqual(read(["A) Walk into the tavern", "B) Hide", "C) Sing", "[You rolled a 4.]", "A) Slip into the crypt"]).last, false,
                       "\"into\" says nothing of what a choice is about")
    }

    /// The narrator gets a line in pieces and asks once, as soon as it needn't wait for the rest.
    func testANoteWrittenInPiecesEndsWhereItEnds() {
        func read(_ text: String) -> [Bool] {
            var heard = HeardChoices(), out: [Bool] = []
            for line in text.components(separatedBy: "\n") {
                let pieces = line.indices.map { String(line[...$0]) }
                let asked = pieces.first { !OptionLine.mayBeOption($0) && !ChoiceList.mayBeMark($0) && !heard.isInNote($0) } ?? line
                let again = heard.isRepeat(asked)
                if ChoiceList.mark(line) != nil { out.append(again) }
            }
            return out
        }
        let first = "A) Ask the ferryman for passage\nB) Search the old boathouse\nC) Wait for the tide\n"
        let anew = "\nA) Pay the ferryman\nB) Break into the boathouse\nC) Sit out the tide"
        XCTAssertEqual(read(first + "[You rolled a 4.]" + anew), [false, false, false, true, true, true])
        XCTAssertEqual(read(first + "[A word out of character,\nover two lines.]" + anew).suffix(3), [true, true, true])
        XCTAssertEqual(read(first + "[You rolled a 4.]\nThe gate falls." + anew).suffix(3), [false, false, false], "the story went on")
    }
}
