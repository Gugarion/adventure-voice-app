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

    /// Name and face, a line, one line of narration, and the same name and face again: they show once until someone
    /// else speaks.
    func testTheNameShowsOnceWithNarrationBetween() {
        let long = "The bell in the tower strikes again and again until the whole square has gone quiet and turned to look."
        let t = TurnParser.parse("{mira} \"The gate is shut.\"\n\n\(long)\n\n{mira} \"I shut it.\"\n\n\(long)\n\n{tomas} \"Why?\"\n\n{mira} \"Listen.\"")
        let b = SpeechLines.blocks(t.body, marks: t.speech)
        XCTAssertEqual(b.map(\.speaker), ["mira", nil, "mira", nil, "tomas", "mira"])
        XCTAssertEqual(b.map(\.showsSpeaker), [true, false, false, false, true, true])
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
        let body = TurnParser.parse("{mira} \"No.\"\n{tomas} \"No.\"\nSilence.").body
        let first = try XCTUnwrap(SpeechLines.place(of: "\"No.\"", in: body, after: 0))
        let second = try XCTUnwrap(SpeechLines.place(of: "\"No.\"", in: body, after: NSMaxRange(first)))
        XCTAssertGreaterThan(second.location, first.location)
        XCTAssertEqual(SpeechLines.place(of: "\"No.\"", in: body, after: NSMaxRange(second)), first)      // read again
        XCTAssertNil(SpeechLines.place(of: "Not there", in: body, after: 0))
    }

    /// The narrator reads neighbouring lines in one go: each block they're in lights its own part.
    func testALineOverTwoBlocksLightsBoth() throws {
        let t = TurnParser.parse("{mira} \"Go,\" she says.\nThe hall empties.\n{tomas} \"Wait.\"")
        let b = SpeechLines.blocks(t.body, marks: t.speech)
        XCTAssertEqual(b.map(\.speaker), ["mira", nil, "tomas"])
        let place = try XCTUnwrap(SpeechLines.place(of: "she says. The hall empties.", in: t.body, after: 0))
        let lit: [String?] = b.map { block in
            SpeechLines.part(of: place, start: block.start, length: block.text.utf16.count)
                .map { (block.text as NSString).substring(with: $0) }
        }
        XCTAssertEqual(lit, ["she says.", "The hall empties.", nil])
    }

    func testNarrationAboutTheNextSpeakerIsntTheLastOnes() {
        XCTAssertEqual(laidOut("{mira} \"Run!\"{narrator} Tomas shouts from the stairs. {tomas}\"Where?\"").count, 3)
        XCTAssertEqual(laidOut("{mira} \"Run!\"{narrator} Mira shouts from the stairs. {tomas}\"Where?\"").count, 2)
        XCTAssertEqual(laidOut("{mira} \"Hello?\"{narrator} Nobody answers.").count, 2)
        XCTAssertEqual(laidOut("{mira} \"Hello?\"{narrator} No one replies.").count, 2)
    }

    func testWordsCutOffByADashEndASentence() {
        XCTAssertEqual(laidOut("{mira} \"Wait\u{2014}\"{narrator} The roof caves in.").count, 2)
        XCTAssertEqual(laidOut("{mira} \"Wait\u{2014}\"{narrator} she says.").count, 1)
    }

    func testAClashKeepsItsSpeakers() {
        let t = TurnParser.parse("[[reconcile: mira, tomas]] {mira} \"Mine!\" {narrator}The rope tightens.")
        XCTAssertNotNil(t.reconcile)
        XCTAssertEqual(t.speech.map(\.key), ["mira"])
        XCTAssertEqual(t.speech.map { (t.body as NSString).substring(with: NSRange(location: $0.start, length: $0.length)) }, ["\"Mine!\""])
    }

    /// Read aloud on another phone, a hidden speaker's words come under an alias, and so does their voice.
    func testHiddenSpeakersAreReadByAlias() {
        let story = UUID(), alias = SpeechMarks.alias("hidden_heir", story: story)
        XCTAssertEqual(SpeechMarks.hidingSpeakers("{mira} \"One.\" { Hidden_Heir |low} \"Two.\" {narrator}Rain.", except: ["mira": "Mira"], story: story),
                       "{mira} \"One.\" {\(alias)|low} \"Two.\" {narrator}Rain.")
        XCTAssertEqual(StoryText.stripTags("{\(alias)|low}Hm."), "Hm.", "still a speaker tag")
        XCTAssertNotEqual(alias, SpeechMarks.alias("hidden_heir", story: UUID()))
        let voice = VoiceProfile(engine: .apple, voice: "low")
        var set = TableVoiceSet(locked: true, narrator: VoiceProfile(engine: .apple, voice: ""), characters: ["hidden_heir": voice], names: [:], clips: [])
        set.addAliases(for: ["hidden_heir", "nobody"], story: story)
        XCTAssertEqual(set.characters[alias], voice)
        XCTAssertEqual(set.characters.count, 2)
    }

    func testAnOlderHostSendsNoSpeech() throws {
        let old = try JSONDecoder().decode(TableEntry.self, from: Data(#"{"id":3,"dm":true,"text":"Hi.","options":[]}"#.utf8))
        XCTAssertNil(old.speech)
        XCTAssertEqual(SpeechLines.blocks(old.text, marks: old.speech ?? []).count, 1)
        let mark = SpeechMark(key: "mira", start: 0, length: 3)
        XCTAssertEqual(try JSONDecoder().decode(SpeechMark.self, from: JSONEncoder().encode(mark)), mark)
    }

    @MainActor
    func testEachTurnKnowsTheMoveThatAnsweredIt() {
        func entry(_ id: Int, _ role: GameSession.Entry.Role, vote: Bool = false) -> GameSession.Entry {
            GameSession.Entry(id: id, role: role, text: "Text \(id)", result: vote ? ChoiceResult(rows: [], dmPick: [], outcome: "") : nil)
        }
        let replies = GameSession.replies([entry(0, .player), entry(1, .dm), entry(2, .player), entry(3, .player),
                                           entry(4, .dm), entry(5, .player, vote: true), entry(6, .dm)])
        XCTAssertEqual(replies, [1: "Text 2"])       // the first move after it; a vote and an open turn have none
    }

    @MainActor
    func testFriendsPhonesGetOnlyKnownSpeakers() {
        let text = "{mira} \"One.\"\n{hidden_heir} \"Two.\""
        let entry = GameSession.Entry(id: 1, role: .dm, text: text, parsed: TurnParser.parse(text), dmTurn: 0)
        let sent = GameSession.tableEntries([entry], latest: 1, keys: [], speakers: ["mira": "Mira"], story: UUID())
        XCTAssertEqual(sent[0].speech?.map(\.key), ["mira", "?1"])
        XCTAssertTrue(sent[0].spoken?.contains("{mira}") ?? false)
        XCTAssertFalse(sent[0].spoken?.contains("hidden_heir") ?? true)
        XCTAssertNil(GameSession.tableEntries([GameSession.Entry(id: 1, role: .dm, text: "Rain.", parsed: TurnParser.parse("Rain."))],
                                              latest: nil, keys: [], speakers: [:], story: UUID())[0].speech)
    }

    /// The text still being written: no half tag, nothing after the first marker.
    func testTheLiveTurn() {
        let t = TurnParser.live("Rain. {mira} \"Run\" {nar")
        XCTAssertEqual(t.body, "Rain.  \"Run\"")
        XCTAssertEqual(said(t), ["mira: \"Run\""])
        XCTAssertEqual(TurnParser.live("Rain.\n[[scene: a secret").body, "Rain.")
    }
}
