import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class DebugMirrorRulesTests: XCTestCase {
    func testEachJobSaysWhatItPaints() {
        XCTAssertEqual(DebugMirrorRules.jobKind(PendingArt(chapter: 1, turn: 3, scene: SceneLine(scene: "A bridge at dusk", cast: [], place: nil))), "scene")
        XCTAssertEqual(DebugMirrorRules.jobKind(PendingArt(key: "captain")), "sheet")
        var draft = PendingArt(key: "captain"); draft.draft = true
        XCTAssertEqual(DebugMirrorRules.jobKind(draft), "draft")
        var fix = PendingArt(key: "captain"); fix.fix = "a shorter coat"; fix.draft = true
        XCTAssertEqual(DebugMirrorRules.jobKind(fix), "fix")
        var layer = PendingArt(key: "captain"); layer.layer = "winter"
        XCTAssertEqual(DebugMirrorRules.jobKind(layer), "layer")
        var lore = PendingArt(scene: "The old lighthouse"); lore.world = "lighthouse"
        XCTAssertEqual(DebugMirrorRules.jobKind(lore), "lore")
    }

    func testThePayloadCarriesTheWordsAndPictures() throws {
        let id = UUID()
        let job = PendingArt(chapter: 2, turn: 7, scene: SceneLine(scene: "The ferry leaves the harbour", cast: ["Mara"], place: "harbour"))
        let body = DebugMirrorRules.payload(storyID: id, storyTitle: "Harbour Lights", job: job, by: "PC",
                                            sentText: "Painted harbour. The ferry leaves",
                                            prompt: ["scene": .string("The ferry leaves the harbour"), "seed": .number(4)],
                                            picture: Data([1, 2, 3]), references: [Data([9]), Data([8, 7])])
        // It survives the trip as JSON.
        let data = try JSON.encoder.encode(body)
        let back = try XCTUnwrap(JSON.parse(data))
        XCTAssertEqual(back["story"]?["id"]?.stringValue, id.uuidString)
        XCTAssertEqual(back["story"]?["title"]?.stringValue, "Harbour Lights")
        XCTAssertEqual(back["tag"]?.stringValue, job.tag)
        XCTAssertEqual(back["kind"]?.stringValue, "scene")
        XCTAssertEqual(back["by"]?.stringValue, "PC")
        XCTAssertEqual(back["collected"], .bool(false))
        XCTAssertEqual(back["sentText"]?.stringValue, "Painted harbour. The ferry leaves")
        XCTAssertEqual(back["prompt"]?["seed"], .number(4))
        XCTAssertEqual(back["job"]?["turn"], .number(7))
        XCTAssertEqual(back["job"]?["scene"]?.stringValue, "The ferry leaves the harbour")
        XCTAssertEqual(back["picture"]?.stringValue.flatMap { Data(base64Encoded: $0) }, Data([1, 2, 3]))
        XCTAssertEqual(back["references"]?.arrayValue?.compactMap { $0.stringValue.flatMap { Data(base64Encoded: $0) } },
                       [Data([9]), Data([8, 7])])
    }

    func testAPictureCollectedLaterSaysItsRequestIsGone() {
        let body = DebugMirrorRules.payload(storyID: UUID(), storyTitle: "T", job: PendingArt(key: "captain"), by: "PC",
                                            sentText: nil, prompt: nil, picture: nil, references: [])
        XCTAssertEqual(body["collected"], .bool(true))
        XCTAssertEqual(body["prompt"], .null)
        XCTAssertEqual(body["sentText"], .null)
        XCTAssertEqual(body["kind"]?.stringValue, "sheet")
    }
}
