import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The text rules every turn goes through. Everything here is made up for the tests.
final class StoryTextTests: XCTestCase {
    func testTurnWithOptionsAndScene() {
        let text = """
        {mira|warm}The door creaks open.
        A) Run
        **B)** Hide
        C: Fight
        [[scene: a dark hall | cast: Mira, Tal | place: Great Hall]]
        """
        let turn = TurnParser.parse(text)
        XCTAssertEqual(turn.body, "The door creaks open.")
        XCTAssertEqual(turn.options.map(\.letter), ["A", "B", "C"])
        XCTAssertEqual(turn.options.map(\.text), ["Run", "Hide", "Fight"])
        XCTAssertEqual(turn.scene, SceneLine(scene: "a dark hall", cast: ["mira", "tal"], place: "great hall"))
    }

    func testTwoClosingOptionsAreButtonsToo() {
        let turn = TurnParser.parse("Pick one.\nA) Left\nB) Right")
        XCTAssertEqual(turn.options.map(\.text), ["Left", "Right"])
        XCTAssertEqual(turn.body, "Pick one.")
    }

    func testIdeasListedTwiceStillGiveButtons() {
        // Session zero: ideas described as a lettered list, then summed up as short options, all in brackets.
        let text = """
        [Let's set up your story. Three ideas:

        A) A sworn sword in the north who finds strange signs in the snow.
        B) A courtier at a war-torn court where two claimants fight.
        C) A nobody with a talent for secrets in the capital.

        A) The north
        B) The war
        C) The capital]
        """
        let turn = TurnParser.parse(text)
        XCTAssertEqual(turn.options.map(\.text), ["The north", "The war", "The capital"])
        XCTAssertTrue(turn.body.hasPrefix("Let's set up your story."))          // no stray bracket
        XCTAssertTrue(turn.body.contains("A) A sworn sword in the north"))      // the long ideas stay readable
        XCTAssertTrue(turn.body.hasSuffix("C) A nobody with a talent for secrets in the capital."))
    }

    func testOutOfCharacterBracketsComeOff() {
        let turn = TurnParser.parse("[Pick what to leave out.\n\nA) Gore\nB) Spiders\nC) Let me name them.]")
        XCTAssertEqual(turn.body, "Pick what to leave out.")
        XCTAssertEqual(turn.options.last?.text, "Let me name them.")
        // A bracketed aside before the story, then a scene line: only the aside's brackets go.
        let mixed = TurnParser.parse("[Welcome back.] The rain falls.\nA) Wait\nB) Go\nC) Hide\n[[scene: rain on a road | cast: | place: road]]")
        XCTAssertEqual(mixed.body, "Welcome back. The rain falls.")
        XCTAssertEqual(mixed.scene?.scene, "rain on a road")
        XCTAssertEqual(TurnParser.withoutOutOfCharacterBrackets("[[scene: x]] Then [this] stays."), "[[scene: x]] Then [this] stays.")
        XCTAssertEqual(TurnParser.withoutOutOfCharacterBrackets("[Note [with] inner] text"), "Note [with] inner text")
    }

    func testSceneLineNeedsAScene() {
        XCTAssertNil(TurnParser.parseScene("[[cast: a | place: b]]"))
        XCTAssertNil(TurnParser.parseScene("Just words"))
    }

    func testTagsAndSpeakable() {
        XCTAssertEqual(StoryText.stripTags("{guard|angry}Halt!"), "Halt!")
        XCTAssertEqual(StoryText.stripTags("No tags {here"), "No tags {here")
        XCTAssertEqual(StoryText.speakable("**A)** Run fast"), "A. Run fast")
        XCTAssertEqual(StoryText.speakable("{mira} *Hello* there"), "Hello there")
        XCTAssertTrue(StoryText.isOptionLine("B: Hide"))
        XCTAssertTrue(StoryText.isOptionLine("{dm}C) Fight"))
        XCTAssertFalse(StoryText.isOptionLine("Bob runs"))
    }

    func testPlayerViewHidesTheVault() {
        let bible = """
        # Story
        Intro
        ## DM Vault
        The secret
        ### Deeper
        More secret
        ## Cast
        Someone
        """
        let shown = StoryText.playerView(of: bible)
        XCTAssertFalse(shown.contains("secret"))
        XCTAssertEqual(shown, "# Story\nIntro\n## Cast\nSomeone")
    }

    func testNumberedVaultHidesEverythingAfter() {
        let shown = StoryText.playerView(of: "Intro\n4. DM Vault\nThe secret\n## Later")
        XCTAssertEqual(shown, "Intro")
    }
}
