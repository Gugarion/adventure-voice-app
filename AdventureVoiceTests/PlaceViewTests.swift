import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A place's views (picture-foundation record §9): the DM names one in a wide shot, and that shot is painted from it.
final class PlaceViewTests: XCTestCase {
    private func view(_ label: String, look: String, draft: Bool? = nil, id: String = "pl-0000000v") -> Plate {
        Plate(id: id, role: .view, file: "\(id).png", lookHash: PlateRules.lookHash(look), label: label, draft: draft,
              engine: PlateRules.pcEngine, kept: Date())
    }

    private func harbour() -> VisualEntry {
        var e = VisualEntry(key: "gull-harbour", kind: "place", name: "Gull Harbour", look: "a stone harbour under white cliffs")
        e.plates = [view("from the north hill", look: e.look, id: "pl-0000000a"),
                    view("inside the lighthouse", look: e.look, id: "pl-0000000b"),
                    view("from the quay", look: e.look, draft: true, id: "pl-0000000c"),
                    view("from the old road", look: "a wooden harbour", id: "pl-0000000d")]     // painted from an older look
        return e
    }

    func testTheSceneLineNamesAView() {
        let line = TurnParser.parseScene("[[scene: the ship comes in | shot: wide | place: gull-harbour | view: North-Hill]]")
        XCTAssertEqual(line?.view, "north-hill")
        XCTAssertEqual(line?.place, "gull-harbour")
        XCTAssertNil(TurnParser.parseScene("[[scene: the ship comes in | shot: wide | place: gull-harbour]]")?.view)
    }

    func testViewNamesAndLabels() {
        XCTAssertEqual(PlateRules.viewID("from the north hill"), "north-hill")
        XCTAssertEqual(PlateRules.viewID("inside the lighthouse"), "inside-lighthouse")
        XCTAssertEqual(PlateRules.viewID("From the top of the old sea wall, at dawn"), "top-old-sea-wall")
        XCTAssertEqual(PlateRules.viewLabel("  North hill. "), "from north hill")
        XCTAssertEqual(PlateRules.viewLabel("inside the lighthouse"), "inside the lighthouse")
        XCTAssertEqual(PlateRules.viewLabel(" ... "), "")
    }

    func testOnlyKeptCurrentViewsCount() {
        let e = harbour()
        XCTAssertEqual(PlateRules.views(of: e).map(\.id), ["pl-0000000a", "pl-0000000b"])
        XCTAssertEqual(PlateRules.viewDrafts(of: e).map(\.id), ["pl-0000000c"])
        XCTAssertEqual(PlateRules.view("north-hill", of: e)?.id, "pl-0000000a")
        XCTAssertNil(PlateRules.view("quay", of: e))          // a draft the host hasn't kept
        XCTAssertNil(PlateRules.view("old-road", of: e))      // painted from an older look
        XCTAssertNil(PlateRules.view(nil, of: e))
    }

    func testTheDMSeesEachPlacesViews() {
        let guide = [harbour(), VisualEntry(key: "mill", kind: "place", name: "Mill", look: "a mill")]
        XCTAssertEqual(PlateRules.viewDigest(guide),
                       "Views (for a wide shot at that place, add | view: <name> to the scene line): gull-harbour: north-hill = from the north hill; inside-lighthouse = inside the lighthouse.")
        XCTAssertNil(PlateRules.viewDigest([VisualEntry(key: "mill", kind: "place", name: "Mill", look: "a mill")]))
    }

    func testAWideShotFromAViewKeepsTheView() {
        let text = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "The ship comes in to the quay",
                                         pictured: [("Gull Harbour", "a stone harbour"), ("Mira", "red hair")], unpictured: [],
                                         placeName: "Gull Harbour", fromView: true)
        XCTAssertTrue(text.contains(PlateRules.viewClause), text)
        XCTAssertLessThan(text.range(of: PlateRules.viewClause)!.lowerBound, text.range(of: "The ship comes in")!.lowerBound)
        XCTAssertFalse(text.contains("a stone harbour"), text)      // the view shows the place; its words aren't repeated
        XCTAssertTrue(text.contains("Picture 2: red hair."), text)
        XCTAssertTrue(text.contains(SceneShotRules.viewMoment + " " + SceneShotRules.viewSoloOnce), text)    // the view is picture 1
        XCTAssertFalse(text.contains(SceneShotRules.soloMoment), text)    // "centred on one person" put a rider on a lone creature
        XCTAssertTrue(text.contains(SceneShotRules.viewOnlyDescribed), text)
        let empty = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "Rain falls on the quay at night",
                                          pictured: [("Gull Harbour", "a stone harbour")], unpictured: [],
                                          placeName: "Gull Harbour", fromView: true)
        XCTAssertTrue(empty.contains(SceneShotRules.viewEmptyMoment), empty)    // "the people interact" invented a crowd
        XCTAssertFalse(empty.contains("appears exactly once"), empty)
        let plain = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "The ship comes in to the quay",
                                          pictured: [("Gull Harbour", "a stone harbour"), ("Mira", "red hair")], unpictured: [],
                                          placeName: "Gull Harbour")
        XCTAssertFalse(plain.contains(PlateRules.viewClause))
        XCTAssertTrue(plain.contains("a stone harbour"))
    }

    func testAViewIsPaintedWithHowTheBuildingsAreMade() {
        let words = PlateRules.viewPrompt(label: "from the north hill", card: "grey slate roofs, whitewashed walls.", style: "Oil painting")
        XCTAssertTrue(words.contains("seen from the north hill, empty, with nobody in it."), words)
        XCTAssertTrue(words.hasSuffix("every building in view, near or far, is made of grey slate roofs, whitewashed walls."), words)
        XCTAssertTrue(PlateRules.viewPrompt(label: "from the quay", card: nil, style: "Oil painting").hasSuffix("shape and colours."))
    }

    func testDraftViewsStayOutOfAUniverse() {
        let out = UniverseLibrary.exportGuide(VisualGuide(style: "", entries: [harbour()]), players: [], readyMade: [], pictures: [.places])
        XCTAssertEqual(out.guide.entries.first?.plates?.map(\.id), ["pl-0000000a", "pl-0000000b"])
        XCTAssertFalse(out.files.contains("pl-0000000c.png"))
    }
}
