import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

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
        let p = Pronunciation(term: "Quellmere", sounds: "KWELL-meer")
        XCTAssertEqual(Pronunciation.respell("Quellmere and Quellmeres", [p]), "kwell-meer and Quellmeres")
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

final class YourPCTests: XCTestCase {
    override func tearDown() {
        for k in [YourPC.hostKey, YourPC.comfyPortKey, YourPC.helperPortKey] {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    func testCleaning() {
        XCTAssertEqual(YourPC.clean(" https://my-pc.example.ts.net:8443/ "), "my-pc.example.ts.net")
        XCTAssertEqual(YourPC.clean("my-pc.example.ts.net"), "my-pc.example.ts.net")
        XCTAssertEqual(YourPC.clean("http://192.168.1.20:8188"), "http://192.168.1.20")
    }

    func testOneAddressGivesEveryService() {
        YourPC.host = "my-pc.example.ts.net"
        XCTAssertEqual(YourPC.comfyURL?.absoluteString, "https://my-pc.example.ts.net:8443")
        XCTAssertEqual(YourPC.helperURL?.absoluteString, "https://my-pc.example.ts.net:8444")
        UserDefaults.standard.set(9000, forKey: YourPC.comfyPortKey)
        XCTAssertEqual(YourPC.comfyURL?.absoluteString, "https://my-pc.example.ts.net:9000")
    }

    func testNotSet() {
        YourPC.host = ""
        XCTAssertNil(YourPC.comfyURL)
        XCTAssertNil(YourPC.helperURL)
    }
}

final class FetchTriesTests: XCTestCase {
    func testRetriesThenGivesUpWithoutBlockingOthers() {
        var f = FetchTries(retryAfter: 10, maxTries: 2)
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(f.next(from: ["a", "b", "c"], limit: 2, now: t0), ["a", "b"])
        XCTAssertEqual(f.next(from: ["a", "b", "c"], limit: 2, now: t0), ["c"])          // a and b were just asked
        XCTAssertEqual(f.next(from: ["a", "b", "c"], limit: 2, now: t0.addingTimeInterval(5)), [])
        f.done("b")
        XCTAssertEqual(f.next(from: ["a", "c"], limit: 2, now: t0.addingTimeInterval(11)), ["a", "c"])
        XCTAssertTrue(f.gaveUp("a"))
        XCTAssertEqual(f.next(from: ["a", "c", "d"], limit: 2, now: t0.addingTimeInterval(30)), ["d"])
    }
}

final class GroupVoiceCommandTests: XCTestCase {
    func testGroupMoments() {
        XCTAssertEqual(VoiceCommand.parse("OK", inCall: true), .agree)
        XCTAssertEqual(VoiceCommand.parse("OK"), .say("OK"), "only during a check-in")
        XCTAssertEqual(VoiceCommand.parse("Let the DM pick.", inChoice: true), .dmPicks)
        XCTAssertEqual(VoiceCommand.parse("Meanwhile, I pocket the key."), .meanwhile("I pocket the key"))
        XCTAssertEqual(VoiceCommand.parse("Meanwhile"), .say("Meanwhile"), "nothing after it goes to the story")
        XCTAssertEqual(VoiceCommand.parse("Confessional: she's terrified"), .confess("she's terrified"))
        XCTAssertEqual(VoiceCommand.parse("What can I say?"), .help)
    }

    func testUndoAsksFirst() {
        XCTAssertEqual(VoiceCommand.parse("Undo that"), .undo)
        XCTAssertEqual(VoiceCommand.parse("yes", confirming: true), .confirm(true))
        XCTAssertEqual(VoiceCommand.parse("no", confirming: true), .confirm(false))
        XCTAssertEqual(VoiceCommand.parse("yes", inVote: true), .vote(true), "no question waiting: a skip vote")
    }

    func testPaintAgainIsACommandNotAMove() {
        for said in ["Repaint", "Repaint the picture.", "re-paint that image", "Paint that again", "paint it again please",
                     "Redraw the picture", "Redo the picture", "Can you paint a new picture?", "new picture", "another image",
                     "Draw the scene again", "repaint the last scene"] {
            XCTAssertEqual(VoiceCommand.parse(said), .paintAgain, said)
        }
        for said in ["Draw!", "paint", "redo", "new scene", "I paint the door red", "I draw my sword again",
                     "Paint a picture of the queen for her", "again"] {
            XCTAssertNotEqual(VoiceCommand.parse(said), .paintAgain, said)
        }
        XCTAssertTrue(VoiceCommand.helpLines.contains { $0.said.contains("Paint that again") })
        XCTAssertTrue(VoiceCommand.spokenHelp(host: false).contains("Paint that again"))
    }

    func testSpokenHelp() {
        XCTAssertTrue(VoiceCommand.spokenHelp(host: true).contains("Next chapter"))
        XCTAssertFalse(VoiceCommand.spokenHelp(host: false).contains("Next chapter"))
    }
}
