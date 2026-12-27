import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Character dossiers: the look as first met plus changes over time (Core/Dossier.swift).
final class DossierRulesTests: XCTestCase {
    private let tamsin = [
        LookTrait(key: "hair", text: "short copper hair"),
        LookTrait(key: "eyes", text: "green eyes"),
        LookTrait(key: "clothing", text: "a white surcoat over mail"),
    ]

    private func at(_ c: Int, _ t: Int = 0) -> StoryMoment { StoryMoment(chapter: c, turn: t) }

    func testMomentsOrderByChapterThenTurn() {
        XCTAssertLessThan(at(2, 9), at(3))
        XCTAssertLessThan(at(3, 1), at(3, 2))
        XCTAssertEqual(at(3).label, "Chapter 3")
        XCTAssertEqual(at(3, 5).label, "Chapter 3, turn 5")
    }

    func testTraitsJoinInAFixedOrder() {
        let look = DossierRules.text([LookTrait(key: "clothing", text: "a white surcoat."), LookTrait(key: "eyes", text: "green eyes")])
        XCTAssertEqual(look, "Green eyes. A white surcoat.")
    }

    func testATraitThatDoesntSayWhatItIsIsNamed() {
        let look = DossierRules.text([LookTrait(key: "hair", text: "long black hair"), LookTrait(key: "eyes", text: "dark blue"),
                                      LookTrait(key: "feather colour", text: "slate-blue flecked with white"),
                                      LookTrait(key: "age", text: "young woman")])
        XCTAssertEqual(look, "Young woman. Eyes: dark blue. Long black hair. Feather colour: slate-blue flecked with white.")
        XCTAssertEqual(DossierRules.named(LookTrait(key: "scales", text: "moss-green scale pattern")), "moss-green scale pattern")
    }

    func testASwapReplacesTheTraitInsteadOfAddingOne() {
        let wolf = LookLayer(id: "wolf", label: "Wolf bite fever", type: .curse, start: at(2, 3), lasts: .progressing, paint: .swap,
                             sets: ["eyes": "amber wolf eyes", "marks": "coarse grey fur along the jaw"])
        let r = DossierRules.resolve(anchor: tamsin, layers: [wolf], at: at(2, 4))
        XCTAssertTrue(r.look.contains("Amber wolf eyes."))
        XCTAssertFalse(r.look.contains("green"), "the old eyes are gone, not painted next to the new ones")
        XCTAssertTrue(r.look.contains("Coarse grey fur along the jaw."))
        XCTAssertEqual(r.sheetLayer, "wolf")
        // Before the bite, the look as first met.
        XCTAssertTrue(DossierRules.resolve(anchor: tamsin, layers: [wolf], at: at(2, 2)).look.contains("Green eyes."))
    }

    func testAReplacedBodyKeepsOnlyWhatItSays() {
        var raven = LookLayer(id: "raven", label: "Raven curse", type: .curse, start: at(3), lasts: .until, paint: .replace,
                              text: "A large black raven")
        raven.keeps = ["eyes"]
        let sling = LookLayer(id: "sling", label: "Broken arm", type: .injury, start: at(2), lasts: .temporary, paint: .onTop,
                              text: "her left arm in a sling", inOtherForms: "a drooping left wing")
        let r = DossierRules.resolve(anchor: tamsin, layers: [sling, raven], at: at(3, 1))
        XCTAssertEqual(r.look, "A large black raven. Still with green eyes.")
        XCTAssertEqual(r.onTop, ["a drooping left wing"], "the sling becomes what the injury looks like on the raven")
        XCTAssertFalse(r.showsDesigns, "a raven wears no surcoat emblem")
        XCTAssertEqual(r.replacedBy, "raven")
    }

    func testAnIllusionIsLeftOutForWhoSeesThroughIt() {
        var mask = LookLayer(id: "glamour", label: "Glamour", type: .disguise, start: at(1), paint: .swap, sets: ["hair": "long black hair"])
        mask.seenThroughBy = ["oren"]
        XCTAssertTrue(DossierRules.resolve(anchor: tamsin, layers: [mask], at: at(1, 2)).look.contains("Long black hair."))
        XCTAssertTrue(DossierRules.resolve(anchor: tamsin, layers: [mask], at: at(1, 2), viewer: "oren").look.contains("Short copper hair."))
    }

    func testAgeingFollowsTheClockAndTheKindsStages() {
        var card = KindCard()
        card.stages = [KindCard.LifeStage(fromAge: 0, label: "young", sets: [:]),
                       KindCard.LifeStage(fromAge: 60, label: "elder", sets: ["hair": "white hair"])]
        var clock = StoryClock()
        clock.set(1200, from: 1)
        clock.set(1240, from: 5)
        XCTAssertEqual(clock.year(in: 4), 1200)
        XCTAssertEqual(clock.year(in: 6), 1240)
        let young = DossierRules.resolve(anchor: tamsin, layers: [], at: at(2), card: card, born: 1175, clock: clock)
        XCTAssertEqual(young.age, 25)
        XCTAssertTrue(young.look.contains("copper"))
        let old = DossierRules.resolve(anchor: tamsin, layers: [], at: at(5), card: card, born: 1175, clock: clock)
        XCTAssertEqual(old.age, 65)
        XCTAssertTrue(old.look.contains("White hair."))
    }

    func testARestatedLookStandsInFromItsChapter() {
        let later = LookLayer(id: "scar", label: "Scarred", start: at(4), lasts: .permanent, paint: .restated, text: "scarred, one arm")
        let cut = LookLayer(id: "mud", label: "Mud", start: at(5), paint: .onTop, text: "caked in mud")
        XCTAssertEqual(DossierRules.resolve(anchor: [LookTrait(key: "look", text: "young, two arms")], layers: [later, cut], at: at(3)).look,
                       "Young, two arms.")
        let r = DossierRules.resolve(anchor: [LookTrait(key: "look", text: "young, two arms")], layers: [later, cut], at: at(5))
        XCTAssertEqual(r.look, "Scarred, one arm.")
        XCTAssertEqual(r.onTop, ["caked in mud"])
        XCTAssertEqual(r.sheetLayer, "scar")
    }

    func testEndingAndMakingAChangeLast() {
        let fever = LookLayer(id: "fever", label: "Fever", type: .illness, start: at(2), paint: .onTop, text: "flushed, sweating",
                              leadsTo: "a pale scar across the cheek", leadsBy: at(3))
        XCTAssertEqual(DossierRules.overdue([fever], at: at(3)).map(\.id), ["fever"])
        XCTAssertEqual(DossierRules.overdue([fever], at: at(2, 5)), [])
        let ended = DossierRules.end([fever], id: "fever", at: at(2, 4))
        XCTAssertEqual(ended.first?.end, at(2, 4))
        XCTAssertTrue(DossierRules.end([fever], id: "fever", at: at(2)).isEmpty, "a change ended before it started is removed")
        let lasting = DossierRules.becomePermanent([fever], id: "fever", at: at(3))
        XCTAssertEqual(lasting.count, 2)
        XCTAssertEqual(lasting[1].lasts, .permanent)
        XCTAssertEqual(lasting[1].text, "a pale scar across the cheek")
        XCTAssertEqual(lasting[1].start, at(3))
        XCTAssertEqual(DossierRules.span(lasting[0]), "Chapter 2 to chapter 3")
        XCTAssertEqual(DossierRules.span(lasting[1]), "From chapter 3")
    }

    func testTraitLinesFromAPlayer() {
        XCTAssertEqual(DossierRules.sets(fromLines: "Eyes: amber wolf eyes\nno colon here\nhair:  grey "), ["eyes": "amber wolf eyes", "hair": "grey"])
    }

    func testTheKindsMustShowTraitsReachAMembersSheet() {
        var card = KindCard()
        card.mustShow = ["a long thin tail ending in a tuft", "small swept-back black horns"]
        XCTAssertEqual(DossierRules.mustShowLine(kindName: "Kethra", card: card),
                       "Like every Kethra, this character has a long thin tail ending in a tuft, small swept-back black horns.")
        XCTAssertNil(DossierRules.mustShowLine(kindName: "Kethra", card: KindCard()))
        let p = KindRules.memberSheetPrompt(look: "an old woman", kindName: "Kethra", kindLook: nil, style: "Ink",
                                            mustShow: DossierRules.mustShowLine(kindName: "Kethra", card: card))
        XCTAssertTrue(p.contains("This character is one of the Kethra. Like every Kethra"), p)
    }

    func testTheDMLineSaysHowEachChangeEnds() {
        var curse = LookLayer(id: "raven", label: "Raven curse", type: .curse, start: at(3), lasts: .until, paint: .replace, text: "a raven")
        curse.until = "until the witch is paid"
        curse.secret = true
        let r = DossierRules.resolve(anchor: tamsin, layers: [curse], at: at(3))
        let line = DossierRules.dmLine(name: "Tamsin", kindName: nil, resolved: r, layers: [curse], at: at(3))
        XCTAssertEqual(line, "Tamsin | Raven curse (until, until the witch is paid, secret)")
        XCTAssertEqual(DossierRules.dmLine(name: "Tamsin", kindName: nil, resolved: r, layers: [curse], at: at(3), includeSecret: false), "Tamsin")
    }

    func testFormSheetsArePaintedFromWordsAndSwapsFromTheSheet() {
        let form = LayerSheetRules.formPrompt("A large black raven. Still with green eyes.", style: "Ink")
        XCTAssertTrue(form.hasPrefix("Ink."))
        XCTAssertFalse(form.contains("picture 1"), "a new body is painted from words only (ComfyUI test T1)")
        let swap = LayerSheetRules.swapPrompt(LayerSheetRules.changes(["eyes": "amber wolf eyes"]), character: true)
        XCTAssertTrue(swap.contains("picture 1"))
        XCTAssertTrue(swap.contains("amber wolf eyes"))
    }

    // MARK: Members of a kind vary

    private var sillari: KindCard {
        var c = KindCard()
        c.mustShow = ["long pointed ears"]
        c.varies = ["hair": "black, deep auburn, ash-blond or silver; cropped to waist-long.", "build": "slight to broad"]
        return c
    }

    func testUnnamedMembersInAScenePaintDifferent() {
        XCTAssertEqual(DossierRules.crowdLine(kindName: "Sillari", card: sillari, shared: "Tall people with long pointed ears and blue-grey skin."),
                       "Every Sillari in the picture, onlookers included, is one of them: tall people with long pointed ears and blue-grey skin. Apart from that, each Sillari who isn't described above looks different from the others: build slight to broad; hair black, deep auburn, ash-blond or silver; cropped to waist-long.")
        XCTAssertEqual(DossierRules.crowdLine(kindName: "Sillari", card: sillari, shared: nil),
                       "Each Sillari who isn't described above looks different from the others: build slight to broad; hair black, deep auburn, ash-blond or silver; cropped to waist-long.")
        XCTAssertNil(DossierRules.crowdLine(kindName: "Sillari", card: KindCard(), shared: "x"))
    }

    func testAMembersOwnLookMustSayWhatVaries() {
        XCTAssertEqual(DossierRules.missingVariety(own: [LookTrait(key: "look", text: "an old woman with a cropped black crop of hair")], card: sillari), ["build"])
        XCTAssertEqual(DossierRules.missingVariety(own: [LookTrait(key: "hair", text: "silver braid"), LookTrait(key: "build", text: "broad")], card: sillari), [])
        XCTAssertEqual(DossierRules.missingVariety(own: [], card: sillari), ["build", "hair"])
    }

    func testLookAlikeMembersAreFound() {
        let a = [LookTrait(key: "hair", text: "Long silver hair"), LookTrait(key: "build", text: "slight")]
        let b = [LookTrait(key: "hair", text: "long  silver hair"), LookTrait(key: "build", text: "slight")]
        let c = [LookTrait(key: "hair", text: "cropped black hair"), LookTrait(key: "build", text: "slight")]
        let pairs = DossierRules.lookAlikes([("ael", a), ("bryn", b), ("cael", c)], card: sillari)
        XCTAssertEqual(pairs.map { "\($0.0)+\($0.1)" }, ["ael+bryn"])
    }

    // MARK: The DM's look tools

    func testChangeLookIsRead() {
        let now = at(2, 3)
        guard case .success(.add(let l)) = LookTools.change(["label": "Raven curse", "paint": "replace", "text": "a large black raven",
                                                             "keeps": ["Eyes"], "lasts": "until", "until": "the witch is paid", "secret": true],
                                                            now: now, existing: []) else { return XCTFail() }
        XCTAssertEqual(l.paint, .replace)
        XCTAssertEqual(l.keeps, ["eyes"])
        XCTAssertEqual(l.lasts, .until)
        XCTAssertEqual(l.start, now)
        XCTAssertEqual(l.secret, true)
        if case .success = LookTools.change(["label": "x", "paint": "swap"], now: now, existing: []) { XCTFail("a swap needs sets") }
        if case .success = LookTools.change(["action": "end", "id": "nope"], now: now, existing: []) { XCTFail("no such change") }
        // An update keeps when the change began.
        var old = l; old.id = "raven"; old.start = at(1)
        guard case .success(.add(let u)) = LookTools.change(["id": "raven", "label": "Raven curse", "paint": "replace", "text": "a raven, moulting"],
                                                            now: now, existing: [old]) else { return XCTFail() }
        XCTAssertEqual(u.start, at(1))
        XCTAssertEqual(LookTools.change(["action": "end", "id": "raven"], now: now, existing: [old]), .success(.end(id: "raven")))
    }

    func testAKindCardMergesAndLocksWhatMembersShare() {
        let first = LookTools.card(["source": "slow, shambling film zombies", "must_show": ["grey skin"], "varies": ["hair": "any"],
                                    "questions": [["question": "Can any of them run?", "decided_by": "dm", "secret": true]]], old: nil)
        XCTAssertFalse(first.locked)
        XCTAssertEqual(first.card?.source, "slow, shambling film zombies")
        XCTAssertEqual(first.card?.openQuestions.count, 0, "a question the DM keeps secret isn't asked of anyone")
        let again = LookTools.card(["must_show": ["green skin"], "questions": [["question": "Can any of them run?"]]], old: first.card)
        XCTAssertTrue(again.locked)
        XCTAssertEqual(again.card?.mustShow, ["grey skin"])
        let asked = LookTools.card(["questions": [["question": "What does the spell cost?", "decided_by": "player", "ask_player": "Sam"]]], old: nil)
        XCTAssertEqual(asked.card?.openQuestions.first?.asks, "Sam")
    }

    func testTheGapsTheDMIsToldAbout() {
        var kind = VisualEntry(key: "sillari-people", kind: KindRules.kind, name: "Sillari", look: "Tall people with silver hair")
        var card = KindCard(); card.varies = ["hair": "black or silver"]; card.mustShow = ["long ears"]
        kind.card = card
        var a = VisualEntry(key: "ael", kind: "character", name: "Ael", look: "x"); a.species = "sillari-people"
        a.traits = [LookTrait(key: "hair", text: "Long silver hair")]
        var b = a; b.key = "bryn"; b.name = "Bryn"
        let g = LookUpkeep.gaps(guide: VisualGuide(style: "", entries: [kind, a, b]), now: at(1)).map(\.message)
        XCTAssertTrue(g.contains { $0.contains("has no `source`") })
        XCTAssertFalse(g.contains { $0.contains("host") && $0.contains("hair") }, "the storyteller can't change a locked look, so it isn't told")
        XCTAssertEqual(LookUpkeep.sharedVariety(guide: VisualGuide(style: "", entries: [kind, a, b])).map(\.key), ["sillari-people"])
        kind.look = "Scaled people with frilled crests"
        kind.card?.varies = ["scales": "green or blue"]
        XCTAssertTrue(LookUpkeep.sharedVariety(guide: VisualGuide(style: "", entries: [kind])).isEmpty, "scaled skin names no scales")
        XCTAssertTrue(g.contains { $0.contains("Ael and Bryn look the same") })
    }

    func testAnOpenQuestionIsAskedOnce() {
        var kind = VisualEntry(key: "sillari-people", kind: KindRules.kind, name: "Sillari", look: "Tall people")
        var card = KindCard(source: "new"); card.questions = [KindCard.KindQuestion(question: "Do they sleep?")]
        kind.card = card
        let guide = VisualGuide(style: "", entries: [kind])
        let standing = LookUpkeep.standing(guide: guide, now: at(1), focus: []) ?? ""
        XCTAssertTrue(standing.contains("Do they sleep?"))
        XCTAssertTrue(standing.contains(LookUpkeep.askOnce))
        kind.card?.source = "new"; kind.card?.mustShow = ["long ears"]; kind.card?.varies = ["build": "slight to broad"]
        kind.card?.questions = []
        let settled = LookUpkeep.standing(guide: VisualGuide(style: "", entries: [kind]), now: at(1), focus: []) ?? ""
        XCTAssertFalse(settled.contains(LookUpkeep.askOnce), "nothing is missing, so nothing is said")
    }

    /// A design changed, so the anchor's sheet was painted again: the sheets edited from it follow.
    func testChangesFollowTheAnchorsNewSheet() {
        func layer(_ id: String, _ paint: LookLayer.Paint, sheet: String?, end: StoryMoment? = nil, secret: Bool? = nil) -> LookLayer {
            var l = LookLayer(id: id, label: id, start: at(2), lasts: .until, paint: paint)
            l.sheet = sheet; l.end = end; l.secret = secret
            return l
        }
        let layers = [layer("wolf-eyes", .swap, sheet: "a.png"), layer("scarred", .restated, sheet: "b.png"),
                      layer("raven", .replace, sheet: "c.png"), layer("sling", .onTop, sheet: nil),
                      layer("not-painted-yet", .swap, sheet: nil), layer("healed", .swap, sheet: "d.png", end: at(4)),
                      layer("ends-later", .swap, sheet: "e.png", end: at(9)), layer("hidden", .swap, sheet: "f.png", secret: true)]
        XCTAssertEqual(LayerSheetRules.followTheAnchor(layers, now: at(5)), ["wolf-eyes", "ends-later"],
                       "a look from an older story keeps the picture it came with, and a secret change shows nothing")
    }

    func testAnOlderStoryIsBroughtUpToDate() {
        var e = VisualEntry(key: "kit", kind: "character", name: "Kit", look: "short copper hair, green eyes")
        e.layers = [LookLayer(id: "scarred", label: "Scarred", start: at(4), lasts: .permanent, paint: .restated, text: "scarred")]
        let note = LookUpkeep.backfillNote(guide: VisualGuide(style: "Ink", entries: [e]), now: at(5)) ?? ""
        XCTAssertTrue(note.contains("split into `traits`"))
        XCTAssertTrue(note.contains("kit (scarred, from chapter 4)"))
        XCTAssertTrue(note.contains("set_clock"))
        e.traits = [LookTrait(key: "hair", text: "short copper hair")]
        e.layers = nil
        XCTAssertNil(LookUpkeep.backfillNote(guide: VisualGuide(style: "Ink", entries: [e], clock: StoryClock(years: ["1": 1200])), now: at(5)))
    }

    func testTheSameWordsInAnotherOrderAreNotANewLook() {
        XCTAssertTrue(DossierRules.sameWords("short copper hair, green eyes", "Green eyes. Short copper hair."))
        XCTAssertFalse(DossierRules.sameWords("short copper hair, green eyes", "Green eyes. Long copper hair."))
    }

    func testASecretChangeNeverPaints() {
        var curse = LookLayer(id: "raven", label: "Raven curse", start: at(1), paint: .replace, text: "a raven")
        curse.secret = true
        XCTAssertEqual(DossierRules.resolve(anchor: tamsin, layers: [curse], at: at(2)).replacedBy, nil)
    }

    // MARK: Older stories

    func testOlderChapterLooksBecomeTheAnchorAndRestatedChanges() {
        var e = VisualEntry(key: "lark", kind: "character", name: "Lark", look: "one arm, grey streak", referenceImage: "sheet-c.png")
        e.sheet = true
        e.since = 7
        e.shares = [SharedUse(key: "domes", on: "coat buttons")]
        e.earlier = [LegacyLookEra(from: 1, look: "young, two arms", referenceImage: "sheet-a.png", sheet: true, why: "Lost an arm",
                                   shares: [SharedUse(key: "corrin", on: "chest")]),
                     LegacyLookEra(from: 4, look: "scarred, two arms", referenceImage: "sheet-b.png", sheet: true, why: "Lost the arm")]
        let m = DossierMigration.migrate(e)
        XCTAssertEqual(m.look, "young, two arms")
        XCTAssertEqual(m.referenceImage, "sheet-a.png")
        XCTAssertEqual(m.firstMet, at(1))
        XCTAssertNil(m.since)
        XCTAssertNil(m.earlier)
        XCTAssertEqual(m.layers?.map(\.start.chapter), [4, 7])
        XCTAssertEqual(m.layers?.map(\.paint), [.restated, .restated])
        XCTAssertEqual(m.layers?.map(\.sheet), ["sheet-b.png", "sheet-c.png"])
        XCTAssertEqual(m.layers?.first?.label, "Lost an arm")
        // Each chapter still paints with the look and picture it had.
        for (chapter, look, sheet) in [(2, "Young, two arms.", "sheet-a.png"), (5, "Scarred, two arms.", "sheet-b.png"), (8, "One arm, grey streak.", "sheet-c.png")] {
            let r = m.resolved(at: at(chapter))
            XCTAssertEqual(r.look, look)
            XCTAssertEqual(m.referenceImage(for: r), sheet)
        }
        // And the designs it showed then.
        XCTAssertEqual(m.sharesAt(at(2)), [SharedUse(key: "corrin", on: "chest")])
        XCTAssertEqual(m.sharesAt(at(8)), [SharedUse(key: "domes", on: "coat buttons")])
    }

    func testAGuideReadFromDiskIsMigrated() throws {
        let json = #"{"style":"Ink","entries":[{"key":"a","kind":"character","name":"A","look":"now","since":3,"earlier":[{"from":1,"look":"before"}]}]}"#
        let g = try JSONDecoder().decode(VisualGuide.self, from: Data(json.utf8))
        XCTAssertEqual(g.entries[0].look, "before")
        XCTAssertEqual(g.entries[0].layers?.first?.text, "now")
        XCTAssertFalse(DossierMigration.needed(g))
        let again = try JSONDecoder().decode(VisualGuide.self, from: JSONEncoder().encode(g))
        XCTAssertEqual(again, g, "a migrated guide reads back the same")
    }
}
