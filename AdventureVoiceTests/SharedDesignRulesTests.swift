import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Shared designs (sigils, uniforms, building styles) look the same on everything that shows them.
final class SharedDesignRulesTests: XCTestCase {
    private let sigil = "A large silver crescent moon above three wavy black lines, on a deep blue field"

    private let emblemNote = "a flat emblem, only a picture on the surface and never part of anyone's body, showing"

    func testAnEmblemIsAFlatPictureInItsUsualPlace() {
        XCTAssertEqual(SharedDesignRules.line(look: sigil, form: .emblem, on: nil, entryKind: "character"),
                       "On the chest of their clothing: \(emblemNote) a large silver crescent moon above three wavy black lines, on a deep blue field.",
                       "a bare emblem line gave a man a pegasus wing")
        XCTAssertEqual(SharedDesignRules.line(look: sigil, form: .emblem, on: nil, entryKind: "place")?.hasPrefix("On one banner over the main entrance: "), true, "one banner, not one on every tower")
        XCTAssertEqual(SharedDesignRules.line(look: sigil, form: .emblem, on: nil, entryKind: "vehicle")?.hasPrefix("On its main sail: "), true)
        XCTAssertEqual(SharedDesignRules.line(look: sigil, form: .emblem, on: "the banners over the gate.", entryKind: "place")?.hasPrefix("On banners over the gate: "), true,
                       "\"the banners\" would otherwise be made blank as a sign")
        XCTAssertNil(SharedDesignRules.line(look: " ", form: .emblem, on: nil, entryKind: "character"))
        XCTAssertEqual(SharedDesignRules.line(look: sigil, form: .emblem, on: "Tabbard, surcoats, banners, shields", entryKind: "character")?
                        .hasPrefix("On the chest of their clothing: "), true, "a list of places is one for every kind of thing, so the usual place is used")
    }

    func testEachFormShowsOnlyWhereItCan() {
        let coat = "A grey surcoat with a gold border over black mail"
        XCTAssertEqual(SharedDesignRules.line(look: coat, form: .clothing, on: nil, entryKind: "character"), "Wearing a grey surcoat with a gold border over black mail.")
        XCTAssertNil(SharedDesignRules.line(look: coat, form: .clothing, on: nil, entryKind: "place"))
        let domes = "Whitewashed walls, turquoise-tiled domes"
        XCTAssertEqual(SharedDesignRules.line(look: domes, form: .building, on: nil, entryKind: "place"), "Buildings: Whitewashed walls, turquoise-tiled domes.")
        XCTAssertNil(SharedDesignRules.line(look: domes, form: .building, on: nil, entryKind: "character"))
        XCTAssertEqual(SharedDesignRules.line(look: "Black and gold stripes", form: .pattern, on: nil, entryKind: KindRules.kind),
                       "On their clothing: black and gold stripes.")
        XCTAssertEqual(SharedDesignRules.line(look: "UV-bright stripes", form: .pattern, on: "hull", entryKind: "vehicle"), "On hull: UV-bright stripes.")
    }

    func testAFormFromTheDMOrAnOlderSave() {
        XCTAssertEqual(SharedDesignRules.Form(nil), .emblem)
        XCTAssertEqual(SharedDesignRules.Form("Building"), .building)
        XCTAssertEqual(SharedDesignRules.Form("heraldry"), .emblem)
    }

    func testDesignsGoAfterTheOwnLook() {
        let look = SharedDesignRules.look("Tall woman, short black hair, deep blue surcoat",
                                          designs: [(sigil, .emblem, "shield"), ("", .emblem, nil), ("domes", .building, nil)],
                                          entryKind: "character")
        XCTAssertEqual(look, "Tall woman, short black hair, deep blue surcoat. On shield: \(emblemNote) a large silver crescent moon above three wavy black lines, on a deep blue field.")
        XCTAssertEqual(SharedDesignRules.look("Grey gatehouse.", designs: [], entryKind: "place"), "Grey gatehouse.")
    }

    func testAnEntrysOwnPlacementWinsOverItsKinds() {
        let kind = [SharedUse(key: "corrin", on: "cloak"), SharedUse(key: "style", on: nil)]
        let own = [SharedUse(key: "corrin", on: "shield"), SharedUse(key: "watch", on: nil), SharedUse(key: "watch", on: "x")]
        XCTAssertEqual(SharedDesignRules.merged(kind: kind, own: own),
                       [SharedUse(key: "corrin", on: "shield"), SharedUse(key: "style", on: nil), SharedUse(key: "watch", on: nil)])
    }

    func testTheDMsLinksAreReadLeniently() {
        let json = JSON.parse(#"[{"key": "Corrin-Sigil", "on": "shield"}, "watch-uniform", {"key": "corrin-sigil"}, {"key": " ", "on": "x"}, {"key": "style", "on": ""}]"#)
        XCTAssertEqual(SharedDesignRules.uses(json),
                       [SharedUse(key: "corrin-sigil", on: "shield"), SharedUse(key: "watch-uniform"), SharedUse(key: "style")])
        XCTAssertNil(SharedDesignRules.uses(nil), "left out: the saved links stay")
        XCTAssertEqual(SharedDesignRules.uses(JSON.parse("[]")), [])
        XCTAssertEqual(SharedDesignRules.key(for: "House Corrin sigil"), "house-corrin-sigil-design")
    }

    private let looks = ["corrin": "A large silver crescent moon above three wavy black lines, on a deep blue field",
                         "domes": "Whitewashed walls, turquoise-tiled domes"]

    func testAnEntryShowsItsKindsDesignsAndItsOwn() {
        let found = SharedDesignRules.designs(own: [SharedUse(key: "corrin", on: "shield"), SharedUse(key: "missing")],
                                              kind: [SharedUse(key: "domes"), SharedUse(key: "corrin", on: "cloak")],
                                              entry: "mira") { key in looks[key].map { ($0, key == "domes" ? SharedDesignRules.Form.building : SharedDesignRules.Form.emblem) } }
        XCTAssertEqual(found.map(\.look), [looks["domes"]!, sigil], "a link to nothing adds nothing")
        XCTAssertEqual(found.map(\.on), [nil, "shield"], "her own placement wins over her kind's")
        XCTAssertTrue(SharedDesignRules.designs(own: [SharedUse(key: "corrin")], kind: [], entry: "corrin") { key in looks[key].map { ($0, SharedDesignRules.Form.emblem) } }.isEmpty,
                      "a design never shows itself")
        let member = KindRules.look("sandy hair", kindName: "Ashkin", kindLook: "porcelain-white skin")
        XCTAssertEqual(SharedDesignRules.look(member, designs: found, entryKind: "character"),
                       "One of the Ashkin: porcelain-white skin. sandy hair. On shield: \(emblemNote) a large silver crescent moon above three wavy black lines, on a deep blue field.",
                       "a building style doesn't show on a person")
    }

    func testEarlierChaptersKeepTheirDesigns() {
        let earlier = [LookEra(from: 1, look: "short black hair", shares: [SharedUse(key: "corrin", on: "chest of the surcoat")])]
        let now = [SharedUse(key: "domes", on: "coat buttons")]
        XCTAssertEqual(SharedDesignRules.shares(at: 2, current: now, since: 3, earlier: earlier), earlier[0].shares)
        XCTAssertEqual(SharedDesignRules.shares(at: 3, current: now, since: 3, earlier: earlier), now)
        XCTAssertEqual(SharedDesignRules.shares(at: 2, current: nil, since: nil, earlier: []), [])
        XCTAssertEqual(SharedDesignRules.shares(at: 1, current: now, since: 3, earlier: [LookEra(from: 1, look: "x")]), [],
                       "a look saved before designs existed shows none")
    }

    func testPictureWordsLeaveADesignLineAlone() {
        let line = SharedDesignRules.look("Grey stone gatehouse with a dark oak gate", designs: [(sigil, .emblem, "the banners over the gate")], entryKind: "place")
        XCTAssertTrue(PictureWords.clean(line).contains("On banners over the gate: \(emblemNote) a large silver crescent"), PictureWords.clean(line))
        let usual = SharedDesignRules.look("Grey stone gatehouse", designs: [(sigil, .emblem, nil)], entryKind: "place")
        XCTAssertTrue(PictureWords.clean(usual).contains("On one banner over the main entrance: "), PictureWords.clean(usual))
    }

    func testDesignTips() {
        func problems(_ t: String) -> String { DescriptionCheck.quick(t, field: .design).map(\.problem).joined(separator: " | ") }
        XCTAssertEqual(problems(sigil), "")
        XCTAssertEqual(problems("Whitewashed walls, wide turquoise-tiled domes, horseshoe arches and carved wooden lattice screens"), "")
        XCTAssertEqual(problems("A deep blue tabard with silver trim over a grey padded jacket, black boots"), "", "a uniform names clothes")
        XCTAssertTrue(problems("a red shield with the letter V and the house motto beneath").contains("never show writing"))
        XCTAssertTrue(problems("seven gold stars in a ring on black").contains("drift"))
        XCTAssertTrue(problems("a blue banner with a silver crescent").contains("what it's on"))
        XCTAssertEqual(DescriptionCheck.Field.look(kind: SharedDesignRules.kind), .design)
    }

    func testDescribePromptAsksOnlyForTheDesign() {
        let emblem = SharedDesignRules.describePrompt(form: .emblem, name: "Silver Wing", currentLook: "")
        XCTAssertTrue(emblem.contains("Silver Wing"))
        XCTAssertTrue(emblem.contains("emblem or sigil"))
        XCTAssertTrue(emblem.contains("Never mention letters"))
        XCTAssertFalse(emblem.contains("current description"))
        let uniform = SharedDesignRules.describePrompt(form: .clothing, name: "", currentLook: "a grey coat")
        XCTAssertTrue(uniform.contains("a shared design"))
        XCTAssertTrue(uniform.contains("each garment"))
        XCTAssertTrue(uniform.contains("Its current description, to replace: a grey coat"))
        XCTAssertTrue(SharedDesignRules.describePrompt(form: .building, name: "x", currentLook: "").contains("roofs"))
    }
}
