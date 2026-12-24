import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The hidden note about what the last turns have in common (DirectorNote).
final class DirectorNoteTests: XCTestCase {
    private typealias Turn = DirectorNote.Turn

    private func people(_ names: String...) -> [DirectorNote.Player] { names.map { DirectorNote.Player(name: $0) } }

    /// Turns with nothing in common.
    private let varied = [
        Turn(body: "Rain drums on the ferry roof.", options: ["Row for the far bank", "Wake Kit"]),
        Turn(body: "Kit laughs and hands Ael the rope.", options: ["Tie it off", "Ask what is so funny"]),
        Turn(body: "Somewhere upstream a bell rings twice.", options: ["Listen", "Douse the lamp"]),
        Turn(body: "Ael finds the map, folded small, inside the boot.", options: ["Read it aloud", "Hide it from Kit"])
    ]

    func testNothingRepeatsNothingSaid() {
        XCTAssertNil(DirectorNote.note(turns: varied, players: people("Kit", "Ael")))
        XCTAssertNil(DirectorNote.note(turns: []))
    }

    func testTheSameOpeningThreeTimes() throws {
        let kits = ["Kit steps up.", "Kit's lamp gutters.", "Kit waits."].map { Turn(body: $0) }
        XCTAssertNil(DirectorNote.note(turns: varied + kits.prefix(2)))
        let note = try XCTUnwrap(DirectorNote.note(turns: varied + kits))
        XCTAssertTrue(note.hasPrefix(DirectorNote.noteTag))
        XCTAssertTrue(note.contains("The last 3 turns all opened with \"kit\"."), note)
    }

    func testTheSameKindOfChoiceThreeTimes() throws {
        let sets = [["Ask Ael about the key", "Go left"], ["Run", "Ask the miller"], ["Ask again", "Sit down"]]
        let turns = zip(varied, sets).map { Turn(body: $0.body, options: $1) }
        let note = try XCTUnwrap(DirectorNote.note(turns: turns))
        XCTAssertTrue(note.contains("starts with \"ask\""), note)
        XCTAssertFalse(note.contains("opened with"), note)
        // A name in front ("Kit: ...") is no kind of choice.
        let named = varied.prefix(3).map { Turn(body: $0.body, options: ["Kit runs", "Something else"]) }
        XCTAssertFalse(DirectorNote.note(turns: named, names: ["Kit"])?.contains("\"kit\"") ?? false)
    }

    func testTheSameOptionsAgainAreOneSet() throws {
        let sets = [["Go left", "Run"], ["Ask Ael", "Climb"], ["Ask Ael", "Climb"], ["Ask Ael", "Climb"]]
        let turns = zip(varied, sets).map { Turn(body: $0.body, options: $1) }
        XCTAssertNil(DirectorNote.note(turns: turns), "a rule answer repeats the options")
        let fresh = turns + [Turn(body: "It is cold on the water.", options: ["Ask Kit", "Dive"]),
                             Turn(body: "You are at the bank.", options: ["Ask again", "Swim"])]
        XCTAssertTrue(try XCTUnwrap(DirectorNote.note(turns: fresh)).contains("starts with \"ask\""))
    }

    func testWhatCountsAsATurn() throws {
        func turn(_ text: String) -> Turn? { Turn(text, TurnParser.parse(text)) }
        XCTAssertNil(turn("[You have twelve gold.\n\nA) Go left\nB) Run\nC) Ask Ael]"), "a rule answer")
        let story = try XCTUnwrap(turn("""
            [Noted.] {bo-key}"Hold the line."{narrator} Rain drums.

            A) Go left
            B) Run
            C) Ask Ael

            [[scene: a ferry in the rain | cast: ael-key]]
            """))
        XCTAssertEqual(story.cast, ["ael-key", "bo-key"])
        XCTAssertEqual(story.options, ["Go left", "Run", "Ask Ael"])
        XCTAssertGreaterThan(story.spoken, 0)
        // Everybody's own options in a fight are much alike every round.
        let fight = try XCTUnwrap(turn("They charge.\n\n[[options: kit]]\nA) Strike\nB) Dodge\n[[options: ael]]\nA) Strike\nB) Run"))
        XCTAssertEqual(fight.options, [])
        // Should the DM ever repeat the note, nobody reads or hears it.
        let echo = "Rain drums.\n[[director]] Counted by the app.\nKit waits."
        XCTAssertFalse(TurnParser.parse(echo).body.contains("director"))
        XCTAssertEqual(TurnParser.spoken(echo, keys: []), "Rain drums.\nKit waits.")
    }

    func testStockPhrasesButNotThingsOrNames() {
        let bodies = [
            "The fire door bangs. The flame stays yellow, and Kit waits by the old Mill Bridge.",
            "She looks at the fire door. The flame stays yellow. You are at the old Mill Bridge.",
            "It is cold by the fire door, but the flame stays yellow. They go to the old Mill Bridge."
        ]
        XCTAssertEqual(DirectorNote.phrases(bodies, names: ["old", "mill", "bridge"]), ["flame stays yellow"])
        XCTAssertEqual(DirectorNote.phrases(Array(bodies.prefix(2))), [], "twice is no habit")
    }

    func testAPhraseOfThePlayersIsTheirs() {
        let turns = varied.prefix(3).map { Turn(body: $0.body + " By salt and cinder, says Kit.") }
        XCTAssertTrue(DirectorNote.note(turns: turns)?.contains("\"salt and cinder\"") ?? false)
        XCTAssertNil(DirectorNote.note(turns: turns, said: ["By salt and cinder! I jump."]))
    }

    /// The filler words are English: another language gets no advice rather than wrong advice.
    func testAnotherLanguageGetsNoAdviceOnWords() throws {
        let doors = ["Die Tür öffnen", "Die Lampe löschen", "Die Mauer hinauf"]
        let turns = doors.map { Turn(body: "Die Tür in der alten Mauer steht offen und das Licht brennt noch immer.", options: [$0]) }
        let note = try XCTUnwrap(DirectorNote.note(turns: turns), "three turns that open alike do so in any language")
        XCTAssertFalse(note.contains("Used again") || note.contains("sets of choices"), note)
    }

    func testAllTalkNeedsFourTurnsOfIt() throws {
        let talk = varied.map { Turn(body: $0.body, spoken: $0.body.count / 2) }
        XCTAssertTrue(try XCTUnwrap(DirectorNote.note(turns: talk)).contains("heavy on talk"))
        let some = varied.map { Turn(body: $0.body, spoken: $0.body.count / 4) }
        XCTAssertNil(DirectorNote.note(turns: some), "a quarter of it is no more than a scene with people in it")
        XCTAssertNil(DirectorNote.note(turns: Array(talk.prefix(3))))
        XCTAssertNil(DirectorNote.note(turns: Array(talk.prefix(3)) + [varied[3]]))
    }

    func testAPlayersCharacterNobodyHasSeen() throws {
        let note = try XCTUnwrap(DirectorNote.note(turns: varied, players: people("Kit", "Ael", "Bo Marrin")))
        XCTAssertTrue(note.contains("Not in the last 4 turns: Bo Marrin."), note)
        XCTAssertNil(DirectorNote.note(turns: varied, players: people("Bo Marrin")), "one player is always in the scene")
        // Told by a short name, or by one the app doesn't know while the picture or a line of theirs shows them.
        let short = varied.dropLast() + [Turn(body: "Bo's oar snaps.")]
        XCTAssertNil(DirectorNote.note(turns: Array(short), players: people("Kit", "Bo Marrin")))
        let shown = varied.dropLast() + [Turn(body: "The captain nods.", cast: ["bo-key"])]
        let bo = DirectorNote.Player(name: "Bo Marrin", key: "bo-key")
        XCTAssertNil(DirectorNote.note(turns: Array(shown), players: people("Kit") + [bo]))
        XCTAssertNotNil(DirectorNote.note(turns: varied, players: people("Kit") + [bo]))
    }

    func testAThreadLeftLying() throws {
        let bible = """
        # The Lantern Road

        ## Open threads
        - **The miller's debt**: who paid it, and why at night?
        - The folded map from the boot.
        Older threads in the south:
        - The drowned bell of the ferry (resolved)

        ## Threadbare Inn
        - Serves a good fish stew.

        ## DM Vault
        ### Threads nobody knows
        - The bell ringer is the lost brother.
        """
        let threads = DirectorNote.threads(in: bible)
        XCTAssertEqual(threads, ["The miller's debt: who paid it, and why at night?", "The folded map from the boot."])
        let more = ["Fog.", "Dawn comes slowly.", "Two herons lift.", "Oars creak."].map { Turn(body: $0) }
        let note = try XCTUnwrap(DirectorNote.note(turns: varied + more, threads: threads))
        XCTAssertTrue(note.contains("miller's debt"), note)
        XCTAssertFalse(note.contains("folded map"), "it was in a turn")
        XCTAssertNil(DirectorNote.note(turns: varied + more, said: ["I'll pay the miller his debt"], threads: threads))
        XCTAssertNil(DirectorNote.note(turns: varied + more + [Turn(body: "Smoke.")], threads: threads), "every fourth turn")
    }

    func testEveryThreadGetsItsTurn() throws {
        let threads = ["The granary burned down", "The missing silver crown", "The unresolved border quarrel"]
        XCTAssertEqual(DirectorNote.threads(in: "# A\n\n## Open threads\n" + threads.map { "- " + $0 }.joined(separator: "\n")), threads)
        let told = ["Fog.", "Dawn comes slowly.", "Two herons lift.", "Oars creak."].map { Turn(body: $0) }
        var named: Set<String> = []
        for rounds in 2...4 {
            let turns = Array(repeatElement(told, count: rounds).joined())
            let note = try XCTUnwrap(DirectorNote.note(turns: turns, threads: threads))
            named.formUnion(threads.filter(note.contains))
        }
        XCTAssertEqual(named, Set(threads))
    }

    func testItStaysShort() throws {
        let long = String(repeating: "word after word ", count: 20)
        let turns = (0..<8).map { n in
            Turn(body: "Kit says the cold lamp burns low and the grey water rises fast and the last bell rings out.",
                 spoken: 60, options: ["Ask Kit", "Take lamp \(n)", "Tell Ael"])
        }
        let note = try XCTUnwrap(DirectorNote.note(turns: turns, threads: [long, long], players: people("Kit", "Ael", "Bo Marrin")))
        XCTAssertEqual(note.components(separatedBy: "\n- ").count, 7, note)
        XCTAssertLessThan(note.count, 900, "about 200 tokens at the very most")
    }
}
