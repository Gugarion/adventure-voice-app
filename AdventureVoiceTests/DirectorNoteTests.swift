import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The hidden note about what the last turns have in common (DirectorNote).
final class DirectorNoteTests: XCTestCase {
    private typealias Turn = DirectorNote.Turn

    /// Turns with nothing in common.
    private let varied = [
        Turn(body: "Rain drums on the ferry roof.", options: ["Row for the far bank", "Wake Kit"]),
        Turn(body: "Kit laughs and hands Ael the rope.", options: ["Tie it off", "Ask what is so funny"]),
        Turn(body: "Somewhere upstream a bell rings twice.", options: ["Listen", "Douse the lamp"]),
        Turn(body: "Ael finds the map, folded small, inside the boot.", options: ["Read it aloud", "Hide it from Kit"])
    ]

    func testNothingRepeatsNothingSaid() {
        XCTAssertNil(DirectorNote.note(turns: varied, players: ["Kit", "Ael"]))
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

    func testStockPhrasesButNotThingsOrNames() {
        let bodies = [
            "The fire door bangs. The flame stays yellow, and Kit waits by the old Mill Bridge.",
            "She looks at the fire door. The flame stays yellow. You are at the old Mill Bridge.",
            "It is cold by the fire door, but the flame stays yellow. They go to the old Mill Bridge."
        ]
        XCTAssertEqual(DirectorNote.phrases(bodies, names: ["old", "mill", "bridge"]), ["flame stays yellow"])
        XCTAssertEqual(DirectorNote.phrases(Array(bodies.prefix(2))), [], "twice is no habit")
        // The filler words are English: another language gets no advice rather than wrong advice.
        let german = Array(repeating: "Die Tür in der alten Mauer steht offen und das Licht brennt noch immer.", count: 4)
        XCTAssertEqual(DirectorNote.phrases(german), [])
    }

    func testAllTalkNeedsFourTurnsOfIt() throws {
        let talk = varied.map { Turn(body: $0.body, spoken: $0.body.count / 2) }
        XCTAssertTrue(try XCTUnwrap(DirectorNote.note(turns: talk)).contains("mostly talk"))
        XCTAssertNil(DirectorNote.note(turns: Array(talk.prefix(3))))
        XCTAssertNil(DirectorNote.note(turns: Array(talk.prefix(3)) + [varied[3]]))
    }

    func testAPlayersCharacterNobodyHasSeen() throws {
        let note = try XCTUnwrap(DirectorNote.note(turns: varied, players: ["Kit", "Ael", "Bo Marrin"]))
        XCTAssertTrue(note.contains("Not in the last 4 turns: Bo Marrin."), note)
        XCTAssertNil(DirectorNote.note(turns: varied, players: ["Bo Marrin"]), "one player is always in the scene")
    }

    func testAThreadLeftLying() throws {
        let bible = """
        # The Lantern Road

        ## Open threads
        - **The miller's debt**: who paid it, and why at night?
        - The folded map from the boot.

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

    func testItStaysShort() throws {
        let long = String(repeating: "word after word ", count: 20)
        let turns = (0..<8).map { _ in
            Turn(body: "Kit says the cold lamp burns low and the grey water rises fast and the last bell rings out.",
                 spoken: 60, options: ["Ask Kit", "Take the lamp", "Tell Ael"])
        }
        let note = try XCTUnwrap(DirectorNote.note(turns: turns, threads: [long, long], players: ["Kit", "Ael", "Bo Marrin"]))
        XCTAssertEqual(note.components(separatedBy: "\n- ").count, 7, note)
        XCTAssertLessThan(note.count, 900, "about 200 tokens at the very most")
    }
}
