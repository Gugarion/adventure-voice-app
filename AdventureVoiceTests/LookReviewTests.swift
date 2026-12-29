import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// "Review everything": one pass over the whole visual guide (Core/LookReview.swift).
final class LookReviewTests: XCTestCase {
    private var guide: VisualGuide {
        var kind = VisualEntry(key: "sillari-people", kind: KindRules.kind, name: "Sillari", look: "Tall people with silver hair")
        kind.card = KindCard(source: "new")
        return VisualGuide(style: "Ink", entries: [
            kind,
            VisualEntry(key: "ael", kind: "character", name: "Ael", look: "blue skin, pointed ears, black hair"),
            VisualEntry(key: "bryn", kind: "character", name: "Bryn", look: "blue skin, pointed ears, white braid"),
        ])
    }

    func testTheRequestCarriesThePainterCardsAndPictures() {
        let text = LookReview.request(guide: guide, painter: .comfyUI, pictured: ["ael"], gaps: [LookUpkeep.Gap(key: "x", message: "A gap.")])
        XCTAssertTrue(text.contains("Qwen Image Edit"))
        XCTAssertTrue(text.contains("- sillari-people · people/species · Sillari: Tall people with silver hair | source: new"))
        XCTAssertTrue(text.contains("- ael · character · Ael: blue skin, pointed ears, black hair | reference picture 1"))
        XCTAssertTrue(text.contains("- A gap."))
    }

    func testTheReplyIsReadLeniently() {
        let reply = """
        Here you go: {"items":[
          {"key":"sillari-people","tips":[{"problem":"Hair is in the kind's look.","fix":"Move it to varies."}],"rewrite":"Tall people","must_show":["blue-grey skin"],"varies":{"hair":"black or silver"}},
          {"key":"ael","tips":[{"problem":"Fine.","fix":""}],"rewrite":"blue skin, pointed ears, black hair."},
          {"key":"ghost","tips":[{"problem":"x","fix":"y"}]},
          {"key":"bryn","tips":[]}],
         "new_kinds":[{"name":"Dune Folk","look":"short people","members":["ael","nobody"]}]}
        """
        let r = LookReview.parse(reply, guide: guide)
        XCTAssertEqual(r.items.map(\.key), ["sillari-people", "ael"], "unknown keys and entries without tips are left out")
        XCTAssertNil(r.items[1].rewrite, "a rewrite that changes nothing isn't offered")
        XCTAssertEqual(r.items[0].mustShow, ["blue-grey skin"])
        XCTAssertEqual(r.newKinds.first?.members, ["ael"])
        XCTAssertEqual(r.changes, 2)
        XCTAssertTrue(LookReview.parse("no json", guide: guide).isEmpty)
    }

    func testApplyAllTakesEverySuggestion() {
        let r = LookReview.Result(items: [LookReview.Item(key: "sillari-people", tips: [], rewrite: "Tall people", mustShow: ["blue-grey skin"],
                                                          varies: ["hair": "black or silver"])],
                                  newKinds: [LookReview.NewKind(name: "Dune Folk", look: "short people", mustShow: [], varies: [:], members: ["bryn"])])
        let out = LookReview.applied(r, to: guide)
        XCTAssertEqual(out.guide.entry("sillari-people")?.look, "Tall people")
        XCTAssertEqual(out.guide.entry("sillari-people")?.card?.varies, ["hair": "black or silver"])
        XCTAssertEqual(out.guide.entry("sillari-people")?.card?.source, "new", "what the card had stays")
        XCTAssertEqual(out.guide.entry("bryn")?.species, "dune-folk-people")
        XCTAssertEqual(out.changed, ["sillari-people", "dune-folk-people", "bryn"])
    }

    func testUndoPutsBackOnlyWhatIsStillAsApplied() {
        let r = LookReview.Result(items: [LookReview.Item(key: "ael", tips: [], rewrite: "green skin, pointed ears, black hair", mustShow: nil, varies: nil),
                                          LookReview.Item(key: "bryn", tips: [], rewrite: "green skin, pointed ears, white braid", mustShow: nil, varies: nil)],
                                  newKinds: [])
        let out = LookReview.applied(r, to: guide)
        let undo = ReviewUndo(before: out.changed.compactMap { guide.entry($0) }, after: out.changed.compactMap { out.guide.entry($0) })
        var later = out.guide
        later.entries[2].reword("the DM changed Bryn since")          // bryn
        later.entries.append(VisualEntry(key: "ferry", kind: "vehicle", name: "Ferry", look: "a raft"))
        let u = undo.undone(later)
        XCTAssertEqual(u.restored, ["ael"])
        XCTAssertEqual(u.skipped, 1)
        XCTAssertEqual(u.guide.entry("ael")?.look, "blue skin, pointed ears, black hair")
        XCTAssertEqual(u.guide.entry("bryn")?.look, "the DM changed Bryn since")
        XCTAssertNotNil(u.guide.entry("ferry"), "what was saved later stays")
    }
}
