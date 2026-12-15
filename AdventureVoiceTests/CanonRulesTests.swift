import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// "Update from universe": the story's canon against its universe's. Every name here is made up.
final class CanonRulesTests: XCTestCase {
    private func entry(_ id: String, _ known: String, common: Bool = true) -> WorldEntry {
        WorldEntry(id: id, kind: .place, name: id.capitalized, known: known, common: common)
    }

    private func look(_ key: String, _ text: String, picture: String? = nil) -> VisualEntry {
        VisualEntry(key: key, kind: "character", name: key.capitalized, look: text, referenceImage: picture)
    }

    private func canon(_ world: [WorldEntry], _ looks: [VisualEntry], style: String = "Ink and wash") -> CanonRules.Canon {
        CanonRules.Canon(world: World(entries: world), looks: VisualGuide(style: style, entries: looks))
    }

    private let everything: Set<String> = ["mill", "ford", "keep", "tower", "orla", "bram", "cass"]

    func testOnlyTheUniversesChangesComeInAndTheStorysStay() {
        let base = canon([entry("mill", "A mill."), entry("ford", "A ford.")], [look("orla", "red coat"), look("bram", "grey beard")])
        let mine = canon([entry("mill", "A burnt mill."), entry("ford", "A ford.")], [look("orla", "red coat"), look("bram", "grey beard")])
        let theirs = canon([entry("mill", "A mill."), entry("ford", "A deep ford."), entry("keep", "A keep.")],
                           [look("orla", "blue coat"), look("bram", "grey beard"), look("cass", "a tall archer")],
                           style: "Oil paint")
        let plan = CanonRules.plan(base: base, mine: mine, theirs: theirs, shownWorld: everything, shownLooks: everything)
        XCTAssertEqual(Set(plan.added.map(\.id)), ["world:keep", "look:cass"])
        XCTAssertEqual(Set(plan.changed.map(\.id)), ["world:ford", "look:orla", "style:style"])
        XCTAssertTrue(plan.conflicts.isEmpty)

        let out = CanonRules.apply(plan, mine: mine, theirs: theirs)
        XCTAssertEqual(out.world.entry("mill")?.known, "A burnt mill.")         // the story's own change stays
        XCTAssertEqual(out.world.entry("ford")?.known, "A deep ford.")          // the universe's comes in
        XCTAssertEqual(out.world.entry("keep")?.known, "A keep.")
        XCTAssertEqual(out.looks.entry("orla")?.look, "blue coat")
        XCTAssertEqual(out.looks.entry("cass")?.look, "a tall archer")
        XCTAssertEqual(out.looks.style, "Oil paint")
    }

    func testAConflictKeepsTheStorysVersionUnlessTheHostPicksTheUniverses() {
        let base = canon([entry("mill", "A mill.")], [look("orla", "red coat")])
        let mine = canon([entry("mill", "A burnt mill.")], [look("orla", "green coat")])
        let theirs = canon([entry("mill", "A stone mill.")], [look("orla", "blue coat")])
        let plan = CanonRules.plan(base: base, mine: mine, theirs: theirs, shownWorld: everything, shownLooks: everything)
        XCTAssertEqual(Set(plan.conflicts.map(\.id)), ["world:mill", "look:orla"])

        let kept = CanonRules.apply(plan, mine: mine, theirs: theirs)
        XCTAssertEqual(kept, mine)
        let picked = CanonRules.apply(plan, mine: mine, theirs: theirs, useTheirs: ["look:orla"])
        XCTAssertEqual(picked.looks.entry("orla")?.look, "blue coat")
        XCTAssertEqual(picked.world.entry("mill")?.known, "A burnt mill.")
    }

    func testRemovedFromTheUniverseStaysInTheStory() {
        let base = canon([entry("mill", "A mill.")], [])
        let mine = canon([entry("mill", "A mill."), entry("tower", "Made in play.")], [])
        let theirs = canon([], [])
        let plan = CanonRules.plan(base: base, mine: mine, theirs: theirs, shownWorld: everything, shownLooks: everything)
        XCTAssertEqual(plan.removed.map(\.id), ["world:mill"])
        XCTAssertEqual(CanonRules.apply(plan, mine: mine, theirs: theirs), mine)   // nothing taken away, nothing made here touched
    }

    func testWithoutABaseEveryDifferenceIsTheHostsChoice() {
        let mine = canon([entry("mill", "A burnt mill."), entry("ford", "A ford.")], [look("orla", "red coat")])
        let theirs = canon([entry("mill", "A mill."), entry("ford", "A ford."), entry("keep", "A keep.")], [look("orla", "red coat")])
        let plan = CanonRules.plan(base: nil, mine: mine, theirs: theirs, shownWorld: everything, shownLooks: everything)
        XCTAssertEqual(plan.added.map(\.id), ["world:keep"])
        XCTAssertEqual(plan.conflicts.map(\.id), ["world:mill"])
        XCTAssertTrue(plan.changed.isEmpty)
        XCTAssertEqual(CanonRules.apply(plan, mine: mine, theirs: theirs).world.entry("mill")?.known, "A burnt mill.")
    }

    func testPlayAloneIsNotAChange() {
        var played = entry("mill", "A mill.")
        played.lastChapter = 4
        played.revealed = true
        played.knownBy = [WorldEntry.Knowing(character: "orla")]
        var met = look("orla", "red coat")
        met.firstMet = StoryMoment(chapter: 3)
        let base = canon([entry("mill", "A mill.")], [look("orla", "red coat")])
        let mine = canon([played], [met])
        var theirs = canon([entry("mill", "A stone mill.")], [look("orla", "blue coat")])
        theirs.looks.entries[0].firstMet = StoryMoment(chapter: 1)
        let plan = CanonRules.plan(base: base, mine: mine, theirs: theirs, shownWorld: everything, shownLooks: everything)
        XCTAssertTrue(plan.conflicts.isEmpty)
        XCTAssertEqual(Set(plan.changed.map(\.id)), ["world:mill", "look:orla"])

        let out = CanonRules.apply(plan, mine: mine, theirs: theirs)
        let mill = out.world.entry("mill")
        XCTAssertEqual(mill?.known, "A stone mill.")
        XCTAssertEqual(mill?.lastChapter, 4)                                    // where play got to stays
        XCTAssertEqual(mill?.revealed, true)
        XCTAssertEqual(mill?.knownBy.map(\.character), ["orla"])
        XCTAssertEqual(out.looks.entry("orla")?.firstMet, StoryMoment(chapter: 3))
    }

    func testTakingTheUniversesVersionKeepsWhatPlayDidAndHides() {
        let keeper = entry("keeper", "A gatekeeper.")
        let base = canon([keeper], [])
        var dead = keeper
        dead.known = "A gatekeeper who lied."
        dead.status = .dead
        dead.retiredBecause = "Fell at the gate."
        dead.name = "The Gatekeeper"                    // a cover name this story still keeps
        var open = keeper
        open.known = "A gatekeeper in disguise."
        open.revealed = true                            // a seed may hold its entries open
        open.name = "Cass"
        let plan = CanonRules.plan(base: base, mine: canon([dead], []), theirs: canon([open], []),
                                   shownWorld: ["keeper"], shownLooks: [])
        XCTAssertEqual(plan.conflicts.map(\.name), ["The Gatekeeper"])     // the story's own name, never the universe's

        let out = CanonRules.apply(plan, mine: canon([dead], []), theirs: canon([open], []), useTheirs: ["world:keeper"])
        let e = out.world.entry("keeper")
        XCTAssertEqual(e?.known, "A gatekeeper in disguise.")
        XCTAssertEqual(e?.status, .dead)                                   // a death in play stays
        XCTAssertEqual(e?.retiredBecause, "Fell at the gate.")
        XCTAssertEqual(e?.revealed, false)                                  // only what this story revealed
    }

    func testADeathInPlayAloneIsNotAChange() {
        var dead = entry("keeper", "A gatekeeper.")
        dead.status = .dead
        let plan = CanonRules.plan(base: canon([entry("keeper", "A gatekeeper.")], []), mine: canon([dead], []),
                                   theirs: canon([entry("keeper", "A gatekeeper.")], []), shownWorld: everything, shownLooks: [])
        XCTAssertTrue(plan.isEmpty)
    }

    func testAStatusOnlyTheUniverseChangedComesIn() {
        var gone = entry("mill", "A mill.")
        gone.status = .gone
        var retired = entry("ford", "A ford.")
        retired.status = .retired
        retired.retiredBecause = "Under water"
        let before = canon([entry("mill", "A mill."), entry("ford", "A ford.")], [])
        let theirs = canon([gone, retired], [])
        let plan = CanonRules.plan(base: before, mine: before, theirs: theirs, shownWorld: everything, shownLooks: [])
        XCTAssertEqual(Set(plan.changed.map(\.id)), ["world:mill", "world:ford"])
        let out = CanonRules.apply(plan, mine: before, theirs: theirs)
        XCTAssertEqual(out.world.entry("mill")?.status, .gone)
        XCTAssertEqual(out.world.entry("ford")?.retiredBecause, "Under water")

        // And back, together with new text.
        let works = canon([entry("mill", "The mill works again."), retired], [])
        let back = CanonRules.plan(base: theirs, mine: theirs, theirs: works, shownWorld: everything, shownLooks: [])
        XCTAssertEqual(CanonRules.apply(back, mine: theirs, theirs: works).world, works.world)
    }

    func testAStatusPlayChangedStaysWhenTheUniversesTextComesIn() {
        var dead = entry("keeper", "A gatekeeper.")
        dead.status = .dead
        var gone = entry("keeper", "A gatekeeper, long gone.")
        gone.status = .gone
        let mine = canon([dead], [])
        let plan = CanonRules.plan(base: canon([entry("keeper", "A gatekeeper.")], []), mine: mine, theirs: canon([gone], []),
                                   shownWorld: ["keeper"], shownLooks: [])
        XCTAssertEqual(plan.changed.map(\.id), ["world:keeper"])
        let e = CanonRules.apply(plan, mine: mine, theirs: canon([gone], [])).world.entry("keeper")
        XCTAssertEqual(e?.known, "A gatekeeper, long gone.")
        XCTAssertEqual(e?.status, .dead)
    }

    func testHiddenEntriesAreCountedNeverNamed() {
        let base = canon([], [])
        let mine = canon([], [])
        let theirs = canon([entry("mill", "A mill."), entry("vault", "A secret vault.", common: false)],
                           [look("orla", "red coat"), look("shade", "a hooded figure")])
        let plan = CanonRules.plan(base: base, mine: mine, theirs: theirs, shownWorld: ["mill"], shownLooks: ["orla"])
        XCTAssertEqual(plan.added.count, 4)
        XCTAssertEqual(plan.hiddenCount, 2)
        XCTAssertEqual(Set(plan.added.compactMap(\.name)), ["Mill", "Orla"])
    }

    func testTheSweepTakesOnlyUnusedPlantedPictures() {
        let c = canon([], [look("orla", "red coat", picture: "orla-new.png")])
        XCTAssertEqual(CanonRules.artFiles(c), ["orla-new.png"])
        let gone = CanonRules.sweep(planted: ["orla-old.png", "orla-new.png"], inUse: CanonRules.artFiles(c).union(["scene-1.jpg"]))
        XCTAssertEqual(gone, ["orla-old.png"])
    }
}
