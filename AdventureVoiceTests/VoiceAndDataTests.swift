import XCTest

final class VoiceCommandTests: XCTestCase {
    let abc = ["A", "B", "C"]

    func testOptions() {
        XCTAssertEqual(VoiceCommand.parse("B", options: abc), .option("B"))
        XCTAssertEqual(VoiceCommand.parse("Option bee.", options: abc), .option("B"))
        XCTAssertEqual(VoiceCommand.parse("see", options: abc), .option("C"))
        XCTAssertEqual(VoiceCommand.parse("B", options: []), .say("B"))
    }

    func testCommands() {
        XCTAssertEqual(VoiceCommand.parse("Say that again."), .repeatLast)
        XCTAssertEqual(VoiceCommand.parse("hands-free off"), .handsFreeOff)
        XCTAssertEqual(VoiceCommand.parse("Stop reading"), .stopReading)
        XCTAssertEqual(VoiceCommand.parse("Skip this scene"), .skip)
        XCTAssertEqual(VoiceCommand.parse("Next chapter"), .nextChapter)
        XCTAssertEqual(VoiceCommand.parse("resolve"), .resolve)
        XCTAssertEqual(VoiceCommand.parse("Ask the DM, who runs the docks?"), .ask("who runs the docks"))
        XCTAssertEqual(VoiceCommand.parse("I open the door"), .say("I open the door"))
    }

    func testVotes() {
        XCTAssertEqual(VoiceCommand.parse("yes", inVote: true), .vote(true))
        XCTAssertEqual(VoiceCommand.parse("no", inVote: true), .vote(false))
        XCTAssertEqual(VoiceCommand.parse("yes"), .say("yes"))
        XCTAssertEqual(VoiceCommand.parse("keep going"), .vote(false))
    }
}

final class PronunciationTests: XCTestCase {
    func testRespellWholeWordsOnly() {
        let p = Pronunciation(term: "Varnhold", sounds: "VARN-hold")
        XCTAssertEqual(Pronunciation.respell("Varnhold and Varnholds", [p]), "varn-hold and Varnholds")
        XCTAssertEqual(Pronunciation.respell("varnhold", [p]), "varnhold")      // matches case by default
    }

    func testPhrasesWinOverWords() {
        let word = Pronunciation(term: "Gate", sounds: "GAYT")
        let phrase = Pronunciation(term: "Iron Gate", sounds: "EYE-urn gayt")
        XCTAssertEqual(Pronunciation.respell("The Iron Gate", [word, phrase]), "The eye-urn gayt")
    }

    func testStoryBeatsEverywhere() {
        let everywhere = Pronunciation(term: "Ka", sounds: "KAH", scope: .everywhere)
        let story = Pronunciation(term: "Ka", sounds: "KAY", scope: .story)
        XCTAssertEqual(Pronunciation.effective([everywhere, story]).map(\.sounds), ["KAY"])
    }

    func testOldSavesWithoutScopeStillLoad() throws {
        let data = Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","term":"Ka","sounds":"KAH","matchCase":true}]"#.utf8)
        let list = try JSONDecoder().decode([Pronunciation].self, from: data)
        XCTAssertEqual(list.first?.where_, .story)
    }
}

final class JSONTests: XCTestCase {
    func testRoundTripIsStable() throws {
        let text = #"{"role":"assistant","content":[{"type":"thinking","signature":"abc/def","n":3,"ok":true,"x":null}]}"#
        let value = try XCTUnwrap(JSON.parse(text))
        let out = String(decoding: try JSON.encoder.encode(value), as: UTF8.self)
        XCTAssertEqual(out, #"{"content":[{"n":3,"ok":true,"signature":"abc/def","type":"thinking","x":null}],"role":"assistant"}"#)
        XCTAssertEqual(JSON.parse(out), value)
        XCTAssertEqual(value["content"]?.arrayValue?.first?["type"]?.stringValue, "thinking")
    }
}
