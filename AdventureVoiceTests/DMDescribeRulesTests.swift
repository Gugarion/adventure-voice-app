import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// "Let the DM describe it": which looks are thin, what the writer is asked, and how a batch reply is read.
final class DMDescribeRulesTests: XCTestCase {
    func testEmptyAndShortLooksAreThin() {
        XCTAssertTrue(DMDescribe.isThin(""))
        XCTAssertTrue(DMDescribe.isThin("   \n "))
        XCTAssertTrue(DMDescribe.isThin("tall and grey"))
        XCTAssertFalse(DMDescribe.isThin("tall, upright, grey-skinned people with long narrow faces and silver eyes"))
    }

    func testOneLookRequestSaysWhatItIs() {
        let kind = DMDescribe.request(name: "Ossari", kind: KindRules.kind, form: nil, current: "")
        XCTAssertTrue(kind.contains("What every one of the Ossari looks like"))
        XCTAssertFalse(kind.contains("What's written now"), "nothing to build on")
        XCTAssertTrue(kind.hasSuffix("Reply with only the look, one line of plain description, and nothing else."))

        let design = DMDescribe.request(name: "House Merrow sigil", kind: SharedDesignRules.kind, form: "clothing", current: "sea green")
        XCTAssertTrue(design.contains("a shared design"))
        XCTAssertTrue(design.contains("It is clothing or uniform."))
        XCTAssertTrue(design.contains("<<<\nsea green\n>>>"))
    }

    func testAskingAgainListsEarlierTakes() {
        let r = DMDescribe.request(name: "Ossari", kind: KindRules.kind, form: nil, current: "",
                                   tried: ["one", "two", "three", "four", " "])
        XCTAssertTrue(r.contains("clearly different take"))
        XCTAssertFalse(r.contains("- one"), "only the last three")
        XCTAssertTrue(r.contains("- two\n- three\n- four"))
    }

    func testWriterKnowsNoSecretsAndFollowsThePainterRules() {
        let rules = DMDescribe.writerRules
        XCTAssertTrue(rules.contains("never a secret"))
        XCTAssertTrue(rules.contains("no letters, words, mottos or numbers"))
        XCTAssertTrue(rules.contains("how they stand"))
        XCTAssertTrue(rules.contains("described empty, with no people in it"))
    }

    func testBatchRequestAndReply() {
        let items = [
            DMDescribe.Item(key: "ossari-people", name: "Ossari", kind: KindRules.kind, form: nil, current: ""),
            DMDescribe.Item(key: "merrow-sigil", name: "Merrow sigil", kind: SharedDesignRules.kind, form: "emblem", current: "a wave"),
        ]
        let req = DMDescribe.batchRequest(items)
        XCTAssertTrue(req.contains("- key ossari-people: What every one of the Ossari"))
        XCTAssertTrue(req.contains("Written now, to build on: a wave"))
        XCTAssertTrue(req.hasSuffix("<key>: <the look>"))

        let reply = """
        Here you go:
        - `ossari-people`: "Upright, a head taller than a human, with smooth slate-grey skin and pale gold eyes."
        key merrow-sigil: A white wave curling over a sea-green field: two crests.
        stranger: should be dropped
        merrow-sigil: a second line for the same key is ignored
        """
        let looks = DMDescribe.parseBatch(reply, keys: items.map(\.key))
        XCTAssertEqual(looks.count, 2)
        XCTAssertEqual(looks["ossari-people"], "Upright, a head taller than a human, with smooth slate-grey skin and pale gold eyes.")
        XCTAssertEqual(looks["merrow-sigil"], "A white wave curling over a sea-green field: two crests.")

        // A reply that ran out of room: its last look stops mid-phrase and is not kept.
        let cut = "ossari-people: Upright, with slate-grey skin.\nmerrow-sigil: A white wave curling over a"
        XCTAssertEqual(DMDescribe.parseBatch(cut, keys: items.map(\.key)).count, 2)
        XCTAssertEqual(DMDescribe.parseBatch(cut, keys: items.map(\.key), cutOff: true), ["ossari-people": "Upright, with slate-grey skin."])
        // A blank line at the end is not the cut-off look; a line the DM ended with a line break is whole.
        XCTAssertEqual(DMDescribe.parseBatch(cut + " field\n ", keys: items.map(\.key), cutOff: true).count, 2)
        XCTAssertEqual(DMDescribe.parseBatch(cut + " field.\n", keys: items.map(\.key), cutOff: true).count, 2)
        XCTAssertEqual(DMDescribe.parseBatch("ossari-people: Upright.\n\n merrow-sigil: A white", keys: items.map(\.key), cutOff: true),
                       ["ossari-people": "Upright."])
    }

    func testBatchIsCapped() {
        let many = (0..<30).map { DMDescribe.Item(key: "k\($0)", name: "N\($0)", kind: "place", form: nil, current: "") }
        let req = DMDescribe.batchRequest(many)
        XCTAssertTrue(req.contains("key k\(DMDescribe.batchLimit - 1):"))
        XCTAssertFalse(req.contains("key k\(DMDescribe.batchLimit):"))
    }

    func testWorldNoteAsksTheDMForWhatThePlayersKnow() {
        let note = DMDescribe.worldNote(name: "Ossari", id: "ossari")
        XCTAssertTrue(note.contains("world entry ossari"))
        XCTAssertTrue(note.contains("update_world"))
        XCTAssertTrue(note.contains("`known`"))
        XCTAssertTrue(note.contains("without revealing them"))
        XCTAssertFalse(note.contains("[["), "a host note never carries an app tag")
    }
}
