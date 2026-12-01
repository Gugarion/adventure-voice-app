import XCTest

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

    func testIncompleteOptionsStayInTheText() {
        let turn = TurnParser.parse("Pick one.\nA) Left\nB) Right")
        XCTAssertTrue(turn.options.isEmpty)
        XCTAssertEqual(turn.body, "Pick one.\nA) Left\nB) Right")
    }

    func testSceneLineNeedsAScene() {
        XCTAssertNil(TurnParser.parseScene("[[cast: a | place: b]]"))
        XCTAssertNil(TurnParser.parseScene("Just words"))
    }

    func testTagsAndSpeakable() {
        XCTAssertEqual(StoryText.stripTags("{guard|angry}Halt!"), "Halt!")
        XCTAssertEqual(StoryText.stripTags("No tags {here"), "No tags {here")
        XCTAssertEqual(StoryText.speakable("**A)** Run fast"), "A... Run fast")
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
