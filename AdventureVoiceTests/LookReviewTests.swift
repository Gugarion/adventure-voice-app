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

    /// One change to a people, applied.
    private func applied(must: [String]? = nil, varies: [String: String]? = nil, to kind: VisualEntry) -> VisualGuide {
        let item = LookReview.Item(key: kind.key, tips: [], rewrite: nil, mustShow: must, varies: varies)
        return LookReview.applied(LookReview.Result(items: [item]), to: VisualGuide(entries: [kind])).guide
    }

    func testApplyAllLeavesNothingInBothLists() throws {
        let before = guide.entries[0]
        let out = applied(must: ["blue skin"], varies: ["hair": "black or silver", "skin": "blue or grey"], to: before)
        let k = try XCTUnwrap(out.entries.first)
        XCTAssertEqual(k.look, "Tall people")
        XCTAssertEqual(k.card?.mustShow, [])
        XCTAssertEqual(k.card?.moved?.map(\.was).sorted(), ["blue skin", "silver hair"])
        XCTAssertEqual(ReviewUndo(before: [before], after: [k]).undone(out).guide.entries, [before], "Undo gives the words back")

        let new = LookReview.NewKind(name: "Dune Folk", look: "short people with red hair", mustShow: [], varies: ["hair": "red or black"],
                                     members: ["ael"])
        XCTAssertEqual(LookReview.applied(LookReview.Result(newKinds: [new]), to: guide).guide.entry("dune-folk-people")?.look, "short people")
    }

    func testApplyAllSettlesOnlyWhatItBroughtOnTheHostsCard() {
        var k = guide.entries[0]
        k.setCardByHost(source: "new", mustShow: ["blue skin"], varies: ["hair": "black or silver"])
        let out = applied(varies: ["hair": "black or silver", "skin": "blue or grey"], to: k).entries[0]
        XCTAssertEqual(out.look, "Tall people with silver hair", "the host had that in both lists")
        XCTAssertEqual(out.card?.mustShow, [], "the skin came with the review")
        XCTAssertEqual(out.card?.by, .player)
    }

    func testTheReviewAsksThePlayerAboutAContradiction() {
        var g = guide
        g.entries[0].card?.varies = ["hair": "black or red"]
        let gaps = LookUpkeep.gaps(guide: g, now: StoryMoment(chapter: 1), forReview: true).map(\.message)
        XCTAssertTrue(gaps.first?.contains("Do all Sillari have silver hair, or does it differ from one to the next?") == true)
        XCTAssertFalse(gaps.contains { $0.contains("`settle`") || $0.contains("[brackets]") }, "that is the storyteller's")
        XCTAssertTrue(LookUpkeep.sharedVariety(guide: g).isEmpty, "no second message that asks for a rewrite")
    }

    func testTheReviewLeavesAContradictionOnTheHostsCardAlone() {
        var g = guide
        g.entries[0].setCardByHost(source: "new", mustShow: [], varies: ["hair": "black or red"])
        XCTAssertFalse(g.entries[0].cardConflicts.isEmpty)
        XCTAssertTrue(LookUpkeep.sharedVariety(guide: g).isEmpty, "the card has buttons for it")
        XCTAssertTrue(LookUpkeep.unsettled(guide: g).isEmpty)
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
