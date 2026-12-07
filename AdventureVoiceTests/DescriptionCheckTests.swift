import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Quick checks that spot writing the picture models take too literally, from the real cases that went wrong.
final class DescriptionCheckTests: XCTestCase {
    private func problems(_ text: String, _ field: DescriptionCheck.Field) -> String {
        DescriptionCheck.quick(text, field: field).map(\.problem).joined(separator: " | ")
    }

    func testStyleThatNamesThingsToPaint() {
        let p = problems("Epic cinematic oil painting, each house represented in its own colors, dramatic light", .style)
        XCTAssertTrue(p.contains("\"house\""), p)
        XCTAssertTrue(problems("Ink and watercolour with heraldic banners", .style).contains("heraldic"))
        XCTAssertEqual(problems("Epic cinematic concept art, richly detailed oil painting, dramatic volumetric light, painterly brushwork", .style), "")
        XCTAssertEqual(problems("Painterly fantasy art in a classic house style, warm palette, soft light", .style), "", "\"house style\" is a way of painting")
    }

    func testOrnamentNamedForABodyPart() {
        XCTAssertTrue(problems("A stern king with a grey beard and an antlered crown of gold", .character).contains("real antlers"))
        XCTAssertTrue(problems("tall king with a crown of silver antlers and a fur cloak", .character).contains("real antlers"))
        XCTAssertTrue(problems("a broad warrior in a helmet with two curved horns, chainmail", .character).contains("real horns"))
        XCTAssertFalse(problems("a hooded cloak, long pointed ears, green eyes, a leather satchel", .character).contains("growing"))
    }

    func testCompanionWrittenIntoALook() {
        XCTAssertTrue(problems("A wiry old gnome with his red fox companion, brass goggles, long white beard", .character).contains("merged"))
        XCTAssertFalse(problems("A wiry old gnome, bald, long white beard, brass goggles on his forehead", .character).contains("merged"))
        XCTAssertFalse(problems("A busy harbour with a lighthouse and a fox weathervane", .place).contains("merged"), "places can have animals")
    }

    func testMadeUpPeopleNeedShapeAndSize() {
        let p = problems("fox-like folk with russet fur, amber eyes and bushy tails", .species)
        XCTAssertTrue(p.contains("how they stand"), p)
        XCTAssertTrue(p.contains("how big"), p)
        XCTAssertEqual(problems("waist-high fox-folk who walk upright, russet fur, amber eyes, bushy tails", .species), "")
    }

    func testPeopleInAPlace() {
        XCTAssertTrue(problems("A sprawling harbour crowded with merchants, grey stone quays and tall cranes", .place).contains("every picture set there"))
        XCTAssertTrue(problems("A three-masted warship with black sails and a crew of forty", .vehicle).contains("crew of"))
        XCTAssertEqual(problems("A lonely white lighthouse on black rocks above a churning grey sea", .place), "")
    }

    func testComparisonsAndUnseenTraits() {
        XCTAssertTrue(problems("a young woman with hair of flame, freckles, a green travelling cloak", .character).contains("hair of flame"))
        XCTAssertTrue(problems("a kind old fisherman, weathered face, yellow oilskin coat, grey stubble", .character).contains("\"kind\""))
        XCTAssertFalse(problems("a kind of lamellar armour in faded blue, a tall spear, a grey cloak", .character).contains("\"kind\""))
    }

    func testLength() {
        XCTAssertTrue(problems("a tall man", .character).contains("very short"))
        XCTAssertTrue(problems(Array(repeating: "word", count: 80).joined(separator: " "), .character).contains("long"))
        XCTAssertEqual(problems("cut her hair short", .lookChange), "", "a change is short by nature")
    }

    func testStoryChangesHaveNoQuickChecks() {
        XCTAssertEqual(problems("Bring the king back with a crown of antlers", .storyChange), "")
    }

    func testDMNoteCoversOnlyWhatItWrote() {
        let note = DescriptionCheck.dmNote(changed: [(name: "King Aldric", kind: "character", look: "stern king, grey beard, an antlered crown of gold, ermine cloak")],
                                           style: "Oil painting, each house represented in its own colors")
        XCTAssertNotNil(note)
        XCTAssertTrue(note!.contains("Art style:"))
        XCTAssertTrue(note!.contains("King Aldric:"))
        XCTAssertTrue(note!.contains("Keep any wording the player chose"))
        XCTAssertNil(DescriptionCheck.dmNote(changed: [(name: "Ashkin", kind: "species", look: "fox-like folk")], style: nil),
                     "a kind's look belongs to the player")
        XCTAssertNil(DescriptionCheck.dmNote(changed: [(name: "Mira", kind: "character", look: "a tall woman")], style: nil),
                     "length alone isn't worth a second save")
    }

    func testSceneNoteForUndescribedGroups() {
        XCTAssertNotNil(DescriptionCheck.sceneNote("the crew scramble to the rails as the captain @rook shouts a warning"))
        XCTAssertNotNil(DescriptionCheck.sceneNote("everyone stares at the stranger in the doorway"))
        XCTAssertNil(DescriptionCheck.sceneNote("two sailors in tarred coats haul on a rope while the captain @rook shouts"))
        XCTAssertTrue(DescriptionCheck.sceneNote("the crowd roars")!.hasPrefix("[[app]]"))
    }

    func testReviewerReplyIsReadLeniently() {
        let quick = [DescriptionCheck.Tip(problem: "q", fix: "f")]
        let reply = """
        Here you go: {"tips":[{"problem":"The crown may grow real antlers.","fix":"Describe it by shape."}],"rewrite":"stern king, a crown of branching gold spikes"}
        """
        let r = DescriptionCheck.parse(reply, original: "stern king, antlered crown", field: .character, quick: quick)
        XCTAssertEqual(r.tips.map(\.problem), ["The crown may grow real antlers."])
        XCTAssertEqual(r.rewrite, "stern king, a crown of branching gold spikes")
        XCTAssertEqual(DescriptionCheck.parse("not json", original: "x", field: .character, quick: quick).tips, quick)
        XCTAssertTrue(DescriptionCheck.parse(#"{"tips":[],"rewrite":"x"}"#, original: "y", field: .character, quick: quick).isEmpty)
        XCTAssertNil(DescriptionCheck.parse(#"{"tips":[{"problem":"p","fix":"f"}],"rewrite":"Stern king."}"#, original: "stern king", field: .character, quick: []).rewrite,
                     "a rewrite that's the same text isn't offered")
        XCTAssertNil(DescriptionCheck.parse(#"{"tips":[{"problem":"p","fix":"f"}],"rewrite":"other"}"#, original: "x", field: .storyChange, quick: []).rewrite)
    }

    func testCheckedTipsOnlyApplyWhileTheWritingIsUnchanged() {
        let c = DescriptionCheck.Checked(text: "stern king, antlered crown",
                                         review: .init(tips: [.init(problem: "p", fix: "f")]))
        XCTAssertTrue(c.applies(to: "Stern king,  antlered crown."))
        XCTAssertFalse(c.applies(to: "stern king, a crown of gold spikes"))
        XCTAssertFalse(DescriptionCheck.Checked(text: "x", review: .init()).applies(to: "x"), "no tips, nothing to show")
        XCTAssertTrue(DescriptionCheck.styleKey.hasPrefix("#"), "visual guide keys never start with #")
    }

    func testRequestNamesWhatItIs() {
        let r = DescriptionCheck.request("antlered crown", field: .character, name: "Aldric", quick: [], context: "Art style: oil")
        XCTAssertTrue(r.contains("The fixed look of Aldric, a character"))
        XCTAssertTrue(r.contains("<<<\nantlered crown\n>>>"))
        XCTAssertTrue(r.contains("Context:\nArt style: oil"))
    }
}
