import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class SpeechMarksTests: XCTestCase {
    private func said(_ turn: ParsedTurn) -> [String] {
        turn.speech.map { $0.key + ": " + (turn.body as NSString).substring(with: NSRange(location: $0.start, length: $0.length)) }
    }

    private func laidOut(_ text: String) -> [String] {
        let t = TurnParser.parse(text)
        return SpeechLines.blocks(t.body, marks: t.speech).map { ($0.speaker.map { $0 + ": " } ?? "") + $0.text }
    }

    func testMarksPointAtTheSpokenWords() {
        let t = TurnParser.parse("\n\n🌊 The door bursts open. {mira|panicked} \"They found us!\" {narrator}Rain hammers the glass.\n{tomas} \"Go,\" he says, \"now.\"\nA) Run\nB) Hide\nC) Wait")
        XCTAssertEqual(said(t), ["mira: \"They found us!\"", "tomas: \"Go,\"", "tomas: \"now.\""])
        XCTAssertFalse(t.body.contains("{"))
        XCTAssertEqual(t.options.count, 3)
    }

    func testTheTextStaysAsItWas() {
        for line in ["{mira} \"Yes.\"", "{ mira |low} Hm.", "No tags", "{unfinished", "{narrator}{mira}\"A\"{tomas}\"B\"", "a {} b"] {
            XCTAssertEqual(SpeechMarks.line(line).text, StoryText.stripTags(line))
        }
    }

    func testWordsWithoutQuotesAndANewLine() {
        XCTAssertEqual(said(TurnParser.parse("{mira} Come closer.\nShe waits.")), ["mira: Come closer."])
        XCTAssertEqual(said(TurnParser.parse("{mira} \u{201C}Come clo")), ["mira: \u{201C}Come clo"])
    }

    func testCutsBetweenSentencesOnly() {
        XCTAssertEqual(laidOut("Rain falls. {mira} \"Run,\" she says. {narrator}Nobody moves in the hall."),
                       ["Rain falls.", "mira: \"Run,\" she says.", "Nobody moves in the hall."])
        XCTAssertEqual(laidOut("{mira} \"Run!\" she shouts."), ["mira: \"Run!\" she shouts."])
        XCTAssertEqual(laidOut("{mira} \"Run!\" {narrator}Mira says."), ["mira: \"Run!\" Mira says."])
        XCTAssertEqual(laidOut("Mr. Vale nods. {vale} \"Go.\""), ["Mr. Vale nods.", "vale: \"Go.\""])
    }

    func testShortNarrationStaysWithItsSpeaker() {
        XCTAssertEqual(laidOut("{mira} \"Wait.\" {narrator}A long breath. {mira} \"Now.\""), ["mira: \"Wait.\" A long breath.  \"Now.\""])
        let long = "The bell in the tower strikes again and again until the whole square has gone quiet and turned to look."
        XCTAssertEqual(laidOut("{mira} \"Wait.\" {narrator}\(long) {mira} \"Now.\"").count, 3)
    }

    func testTwoSpeakersInOneSentenceStayProse() {
        let text = "{mira} \"Yes,\" {narrator}and {tomas} \"no,\" {narrator}they say at once."
        XCTAssertEqual(laidOut(text), [TurnParser.parse(text).body])
    }

    func testTheNameShowsOnceForLinesInARow() {
        let t = TurnParser.parse("{mira} \"One.\"\n{mira} \"Two.\"\n{tomas} \"Three.\"\n\nThey wait.\n\nAnd wait.")
        let b = SpeechLines.blocks(t.body, marks: t.speech)
        XCTAssertEqual(b.map(\.showsSpeaker), [true, false, true, false])
        XCTAssertEqual(b.last?.text, "They wait.\n\nAnd wait.")
        XCTAssertEqual(SpeechLines.blocks("Only told.\n\nSo.", marks: []).map(\.text), ["Only told.\n\nSo."])
    }

    /// Someone the phone may not know loses their key too, and stays apart from another stranger.
    func testStrangersKeepNoKey() {
        let t = TurnParser.parse("{hidden_heir} \"One.\"\n{mira} \"Two.\"\n{spy} \"Three.\"\n{hidden_heir} \"Four.\"")
        XCTAssertEqual(SpeechMarks.known(t.speech, to: ["mira": "Mira"]).map(\.key), ["?1", "mira", "?2", "?1"])
        XCTAssertEqual(SpeechMarks.known(t.speech, to: [:]).map(\.key), ["?1", "?2", "?3", "?1"])
    }

    func testARepeatedPhraseLightsTheNextOne() throws {
        let t = TurnParser.parse("{mira} \"No.\"\n{tomas} \"No.\"\nSilence.")
        let b = SpeechLines.blocks(t.body, marks: t.speech)
        let first = try XCTUnwrap(SpeechLines.place(of: "\"No.\"", in: b, after: 0))
        let second = try XCTUnwrap(SpeechLines.place(of: "\"No.\"", in: b, after: first.end))
        XCTAssertEqual([first.block, second.block], [0, 1])
        XCTAssertEqual(SpeechLines.place(of: "\"No.\"", in: b, after: second.end)?.block, 0)      // read again
        XCTAssertNil(SpeechLines.place(of: "Not there", in: b, after: 0))
    }

    func testAnOlderHostSendsNoSpeech() throws {
        let old = try JSONDecoder().decode(TableEntry.self, from: Data(#"{"id":3,"dm":true,"text":"Hi.","options":[]}"#.utf8))
        XCTAssertNil(old.speech)
        XCTAssertEqual(SpeechLines.blocks(old.text, marks: old.speech ?? []).count, 1)
        let mark = SpeechMark(key: "mira", start: 0, length: 3)
        XCTAssertEqual(try JSONDecoder().decode(SpeechMark.self, from: JSONEncoder().encode(mark)), mark)
    }

    func testFriendsPhonesGetOnlyKnownSpeakers() {
        let text = "{mira} \"One.\"\n{hidden_heir} \"Two.\""
        let entry = GameSession.Entry(id: 1, role: .dm, text: text, parsed: TurnParser.parse(text), dmTurn: 0)
        let sent = GameSession.tableEntries([entry], latest: nil, keys: [], speakers: ["mira": "Mira"])
        XCTAssertEqual(sent[0].speech?.map(\.key), ["mira", "?1"])
        XCTAssertNil(GameSession.tableEntries([GameSession.Entry(id: 1, role: .dm, text: "Rain.", parsed: TurnParser.parse("Rain."))],
                                              latest: nil, keys: [])[0].speech)
    }

    /// The text still being written: no half tag, nothing after the first marker.
    func testTheLiveTurn() {
        let t = TurnParser.live("Rain. {mira} \"Run\" {nar")
        XCTAssertEqual(t.body, "Rain.  \"Run\"")
        XCTAssertEqual(said(t), ["mira: \"Run\""])
        XCTAssertEqual(TurnParser.live("Rain.\n[[scene: a secret").body, "Rain.")
    }
}
