import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class HeardWordsTests: XCTestCase {
    func testABetterGuessReplacesTheOldOne() {
        var h = HeardWords()
        for t in ["I", "I open", "I opened the", "I open the red door."] { h.hear(t) }
        XCTAssertEqual(h.text, "I open the red door.")
    }

    func testWordsBeforeAPauseAreKept() {
        var h = HeardWords()
        h.hear("I open the red door")
        h.pause()
        for t in ["then", "then I call", "then I call out for Mira"] { h.hear(t) }
        XCTAssertEqual(h.text, "I open the red door then I call out for Mira")
    }

    func testAShortStartBeforeAPauseIsKept() {
        var h = HeardWords()
        h.hear("Wait here")
        h.hear("the lantern is still burning", afterPause: true)
        XCTAssertEqual(h.text, "Wait here the lantern is still burning")
        h.hear("the", afterPause: true)
        h.hear("the lantern goes out")
        XCTAssertEqual(h.text, "Wait here the lantern is still burning the lantern goes out", "the same opening again after a pause")
    }

    func testTheLastWordOnAShortReplyAfterAPauseIsNotDoubled() {
        for (guess, last) in [("see", "C."), ("be", "B."), ("option see", "Option C."), ("OK", "Okay.")] {
            var h = HeardWords()
            h.hear(guess)
            h.hear(last, afterPause: true, final: true)
            XCTAssertEqual(h.text, last)
        }
    }

    func testTwoShortRepliesAroundAPauseAreBothKept() {
        for (first, second) in [("Wait", "Run"), ("No", "Go"), ("open door", "take rope"), ("North", "South"), ("Run", "Gun"), ("Yes", "Yet"),
                                ("go north", "go south"), ("open the door", "open the book")] {
            var h = HeardWords()
            h.hear(first)
            h.hear(second, afterPause: true, final: true)
            XCTAssertEqual(h.text, first + " " + second)
        }
    }

    func testAGuessThatCarriesOnAfterAPauseIsNotDoubled() {
        var h = HeardWords()
        h.hear("I open the red door")
        h.pause()
        h.hear("I open the red door. Then I run")
        XCTAssertEqual(h.text, "I open the red door. Then I run")
    }

    func testTheFinalWordingReplacesTheGuess() {
        for (guess, last) in [("I opened the red door", "I open the red door."), ("option be", "Option B."), ("I'm going", "I am going")] {
            var h = HeardWords()
            h.hear(guess)
            h.hear(last, final: true)
            XCTAssertEqual(h.text, last)
        }
    }

    func testLateWordsAfterAPauseAreKeptWhileItFinishes() {
        var h = HeardWords()
        h.hear("I open the red door")
        h.pause()
        h.hear("then I call out for Mira", afterPause: true, final: true)
        XCTAssertEqual(h.text, "I open the red door then I call out for Mira")
    }

    func testSilenceBeforeTheMicWarmsUpDoesntMakeAHumAVoice() {
        var p = TalkPause(now: 0)
        p.heardSound(-120, at: 0)
        p.heardWords(at: 0.5)
        for i in 1...40 { p.heardSound(-55, at: Double(i) / 10) }
        XCTAssertTrue(p.isOver(at: 4, silence: 2.5, nothing: 45))
    }

    func testWordsJoinTheBoxWithoutLosingWhatIsThere() {
        XCTAssertEqual(TypedText.adding("two", to: ""), "two")
        XCTAssertEqual(TypedText.adding("two", to: "one"), "one\ntwo")
        XCTAssertEqual(TypedText.adding("two", to: "one\ntwo"), "one\ntwo", "never twice")
        XCTAssertEqual(TypedText.adding("  ", to: "one"), "one")
        XCTAssertEqual(TypedText.removing("one", from: "one\ntwo"), "two")
        XCTAssertEqual(TypedText.removing("one", from: "one"), "")
        XCTAssertNil(TypedText.removing("one", from: "ones"), "the words were changed")
    }

    func testShortWordsBeforeAPauseAreKept() {
        for (old, new) in [("I run", "I turn around"), ("I wait", "I walk out"), ("Wait", "What is that")] {
            var h = HeardWords()
            h.hear(old)
            h.hear(new, afterPause: true)
            XCTAssertEqual(h.text, old + " " + new)
        }
        var h = HeardWords()
        h.hear("option be")
        h.hear("Option B.", afterPause: true)
        XCTAssertEqual(h.text, "Option B.", "a better guess at the same words")
    }

    func testAFinalWordingAfterAPauseLosesNothing() {
        var h = HeardWords()
        h.hear("I open the red door")
        h.pause()
        h.hear("I open the chest", final: true)
        XCTAssertEqual(h.text, "I open the red door I open the chest")
    }

    func testARecogniserThatEndsLosesNothing() {
        var h = HeardWords()
        h.hear("I open the red door")
        h.keep()
        h.hear("")
        XCTAssertEqual(h.text, "I open the red door")
        h.hear("and I open")
        h.hear("and I open the box")
        XCTAssertEqual(h.text, "I open the red door and I open the box")
    }

    /// Talks from half a second to `until` at -20 dB, with only the room's noise after; words stop at `words`.
    private func talk(until: TimeInterval, to end: TimeInterval, words: TimeInterval, noise: Double = -55) -> TalkPause {
        var p = TalkPause(now: 0)
        for i in 0...Int(end * 10) {
            let t = Double(i) / 10
            p.heardSound(t > 0.5 && t <= until ? -20 : noise, at: t)
            if t > 0.5 && t <= words { p.heardWords(at: t) }
        }
        return p
    }

    func testLateWordsDontEndTheReplyWhileSomeoneTalks() {
        let p = talk(until: 8, to: 8, words: 4)
        XCTAssertFalse(p.isOver(at: 8, silence: 2.5, nothing: 45), "4 seconds without new words, still talking")
        XCTAssertFalse(p.isOver(at: 10, silence: 2.5, nothing: 45))
        XCTAssertTrue(p.isOver(at: 10.6, silence: 2.5, nothing: 45), "2.5 seconds after the talking stopped")
    }

    func testANoisyRoomDoesntHoldItOpenForever() {
        let p = talk(until: 60, to: 60, words: 4)
        XCTAssertTrue(p.isOver(at: 60, silence: 2.5, nothing: 45), "sound without words for a minute")
        let steady = talk(until: 4, to: 7, words: 4, noise: -35)
        XCTAssertTrue(steady.isOver(at: 7, silence: 2.5, nothing: 45), "a steady hum isn't a voice")
    }

    func testNothingSaidWaitsLonger() {
        let p = TalkPause(now: 0)
        XCTAssertFalse(p.isOver(at: 44, silence: 2.5, nothing: 45))
        XCTAssertTrue(p.isOver(at: 45, silence: 2.5, nothing: 45))
        XCTAssertEqual(p.quiet(at: 44), 0)
    }

    func testTheScreenSaysWhetherItStillListens() {
        XCTAssertEqual(ListenState.of(heardAnything: false, quiet: 0, silence: 2.5), .waiting)
        XCTAssertEqual(ListenState.of(heardAnything: true, quiet: 0.5, silence: 2.5), .hearing)
        XCTAssertEqual(ListenState.of(heardAnything: true, quiet: 1.5, silence: 2.5), .pausing)
    }
}
