import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Every way the DM writes its A/B/C options is recognised the same way for the buttons and for reading
/// aloud, so no option is shown but left unread.
final class OptionLineTests: XCTestCase {
    func assertOption(_ line: String, _ letter: String, _ text: String, file: StaticString = #filePath, line l: UInt = #line) {
        guard let m = OptionLine.match(line) else { return XCTFail("not read as an option: \(line)", file: file, line: l) }
        XCTAssertEqual(m.letter, letter, line, file: file, line: l)
        XCTAssertEqual(m.text, text, line, file: file, line: l)
        XCTAssertEqual(OptionLine.spoken(line), "\(letter). \(text)", file: file, line: l)
    }

    func testTheShapesOptionsComeIn() {
        assertOption("A) Run", "A", "Run")
        assertOption("B. Hide in the crates.", "B", "Hide in the crates.")
        assertOption("C: Fight", "C", "Fight")
        assertOption("**A)** Run for the lift", "A", "Run for the lift")
        assertOption("**B) Bluff past the guards.**", "B", "Bluff past the guards.")
        assertOption("**B.** Bluff past the guards", "B", "Bluff past the guards")
        assertOption("(C) Wait in the dark", "C", "Wait in the dark")
        assertOption("- A) Run", "A", "Run")
        assertOption("• B) Hide", "B", "Hide")
        assertOption("* C) Fight", "C", "Fight")
        assertOption("Option B: Hide", "B", "Hide")
        assertOption("**Option C)** Fight", "C", "Fight")
        assertOption("B — Jettison the dark pod", "B", "Jettison the dark pod")
        assertOption("B – Jettison the dark pod", "B", "Jettison the dark pod")
        assertOption("B - Jettison the dark pod", "B", "Jettison the dark pod")
        assertOption("   B)   Indented", "B", "Indented")
        assertOption("B)Tight", "B", "Tight")
    }

    func testWhatTheOptionSaysIsKept() {
        assertOption("B) \"Let's talk,\" you say — and step out.", "B", "\"Let's talk,\" you say — and step out.")
        assertOption("B) Ask Mara: \u{201C}Can you fly it?\u{201D}", "B", "Ask Mara: \u{201C}Can you fly it?\u{201D}")
        assertOption("B) Hide. Then wait. Then strike!", "B", "Hide. Then wait. Then strike!")
        assertOption("B) Take the *quiet* way", "B", "Take the *quiet* way")
        assertOption("B) Pay 50 credits", "B", "Pay 50 credits")
    }

    func testSpeakerTagsInAnOptionDontHideIt() {
        assertOption("{dm}C) Fight", "C", "Fight")
        assertOption("{narrator|calm} B) Hide", "B", "Hide")
        assertOption("B) {mara|wry} \"Fine, we hide.\"", "B", "\"Fine, we hide.\"")
        assertOption("**B)** {guard|angry}Halt there", "B", "Halt there")
    }

    func testOrdinaryLinesAreNotOptions() {
        for line in ["Bob runs.", "A man walks in.", "Beyond the door, silence.", "C3-PX blinks.", "", "B)", "**B)**",
                     "Ahead lies the dark.", "Option one is gone.", "Between the two of them, nothing."] {
            XCTAssertNil(OptionLine.match(line), line)
        }
    }

    func testWaitingForTheRestOfALine() {
        for partial in ["", "  ", "B", "**", "**B", "- ", "(", "Opt", "Option ", "Option B", "B)", "B.", "B ", "{mara|",
                        "{dm}", "B) Hid"] {
            XCTAssertTrue(OptionLine.mayBeOption(partial), partial)
        }
        for partial in ["Bob", "The ", "\"Run", "A man", "Beyond the door", "Oh no"] {
            XCTAssertFalse(OptionLine.mayBeOption(partial), partial)
        }
    }

    /// The buttons and the reading agree: every option button is a line the narrator reads.
    func testButtonsAndReadingAgree() {
        let turns = [
            "The pod shudders.\n\nA) Seal the hatch\nB) Jettison the dark pod\nC) Call the bridge",
            "Mara frowns.\n\n**A)** Seal the hatch\n**B)** {mara|wry} \"Dump it,\" Mara says.\n**C)** Wait",
            "Choose:\n- A. Run. Fast.\n- B. Hide — now.\n- C. Fight",
            "What now?\nOption A: Climb\nOption B: Swim\nOption C: Wait",
        ]
        for text in turns {
            let parsed = TurnParser.parse(text)
            XCTAssertEqual(parsed.options.map(\.letter), ["A", "B", "C"], text)
            let read = text.components(separatedBy: "\n").compactMap(OptionLine.spoken)
            XCTAssertEqual(read, parsed.options.map { "\($0.letter). \($0.text)" }, text)
        }
    }

    func testAnOptionReadAloudIsNeverDroppedForSoundingQuick() {
        // 40 characters read in 1 second: too quick for a story line, fine for an option.
        let quick = NarrationRules.ClipStats(seconds: 1.0, silentFraction: 0.2, clippedFraction: 0, finite: true)
        XCTAssertFalse(NarrationRules.clipLooksRight(quick, characters: 40))
        XCTAssertTrue(NarrationRules.clipLooksRight(quick, characters: 40, lenient: true))
        let quiet = NarrationRules.ClipStats(seconds: 3, silentFraction: 0.8, clippedFraction: 0, finite: true)
        XCTAssertTrue(NarrationRules.clipLooksRight(quiet, characters: 40, lenient: true))
        let broken = NarrationRules.ClipStats(seconds: 3, silentFraction: 0.1, clippedFraction: 0, finite: false)
        XCTAssertFalse(NarrationRules.clipLooksRight(broken, characters: 40, lenient: true))
        let runOn = NarrationRules.ClipStats(seconds: 30, silentFraction: 0.1, clippedFraction: 0, finite: true)
        XCTAssertFalse(NarrationRules.clipLooksRight(runOn, characters: 40, lenient: true))
    }
}
