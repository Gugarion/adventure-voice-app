import XCTest

/// Shared designs (sigils, uniforms, building styles) look the same on everything that shows them.
final class SharedDesignRulesTests: XCTestCase {
    private let sigil = "A large silver crescent moon above three wavy black lines, on a deep blue field"

    func testALineSaysWhereTheDesignShows() {
        XCTAssertEqual(SharedDesignRules.line(look: sigil, on: "chest of the surcoat"), "Chest of the surcoat: \(sigil).")
        XCTAssertEqual(SharedDesignRules.line(look: sigil, on: "the banners over the gate"), "Banners over the gate: \(sigil).",
                       "\"the banners\" would be made blank as a sign")
        XCTAssertEqual(SharedDesignRules.line(look: "Whitewashed walls, turquoise domes.", on: nil), "Whitewashed walls, turquoise domes.")
        XCTAssertEqual(SharedDesignRules.line(look: sigil, on: "  "), "\(sigil).")
    }

    func testDesignsGoAfterTheOwnLook() {
        let look = SharedDesignRules.look("Tall woman, short black hair, deep blue surcoat",
                                          designs: [(sigil, "chest of the surcoat"), ("", "shield")])
        XCTAssertEqual(look, "Tall woman, short black hair, deep blue surcoat. Chest of the surcoat: \(sigil).")
        XCTAssertEqual(SharedDesignRules.look("Grey gatehouse.", designs: []), "Grey gatehouse.")
    }

    func testAnEntrysOwnPlacementWinsOverItsKinds() {
        let kind = [SharedUse(key: "varn", on: "cloak"), SharedUse(key: "style", on: nil)]
        let own = [SharedUse(key: "varn", on: "shield"), SharedUse(key: "watch", on: nil), SharedUse(key: "watch", on: "x")]
        XCTAssertEqual(SharedDesignRules.merged(kind: kind, own: own),
                       [SharedUse(key: "varn", on: "shield"), SharedUse(key: "style", on: nil), SharedUse(key: "watch", on: nil)])
    }

    func testTheDMsLinksAreReadLeniently() {
        let json = JSON.parse(#"[{"key": "Varn-Sigil", "on": "shield"}, "watch-uniform", {"key": "varn-sigil"}, {"key": " ", "on": "x"}, {"key": "style", "on": ""}]"#)
        XCTAssertEqual(SharedDesignRules.uses(json),
                       [SharedUse(key: "varn-sigil", on: "shield"), SharedUse(key: "watch-uniform"), SharedUse(key: "style")])
        XCTAssertNil(SharedDesignRules.uses(nil), "left out: the saved links stay")
        XCTAssertEqual(SharedDesignRules.uses(JSON.parse("[]")), [])
        XCTAssertEqual(SharedDesignRules.key(for: "House Varn sigil"), "house-varn-sigil-design")
    }

    private let looks = ["varn": "A large silver crescent moon above three wavy black lines, on a deep blue field",
                         "domes": "Whitewashed walls, turquoise-tiled domes"]

    func testAnEntryShowsItsKindsDesignsAndItsOwn() {
        let found = SharedDesignRules.designs(own: [SharedUse(key: "varn", on: "chest of the surcoat"), SharedUse(key: "missing")],
                                              kind: [SharedUse(key: "domes", on: "buildings"), SharedUse(key: "varn", on: "cloak")],
                                              entry: "mira") { looks[$0] }
        XCTAssertEqual(found.map(\.look), [looks["domes"]!, sigil], "a link to nothing adds nothing")
        XCTAssertEqual(found.map(\.on), ["buildings", "chest of the surcoat"], "her own placement wins over her kind's")
        XCTAssertTrue(SharedDesignRules.designs(own: [SharedUse(key: "varn")], kind: [], entry: "varn") { looks[$0] }.isEmpty,
                      "a design never shows itself")
        let member = KindRules.look("sandy hair", kindName: "Ashkin", kindLook: "porcelain-white skin")
        XCTAssertEqual(SharedDesignRules.look(member, designs: [(sigil, "cloak")]),
                       "One of the Ashkin: porcelain-white skin. sandy hair. Cloak: \(sigil).")
    }

    func testEarlierChaptersKeepTheirDesigns() {
        let earlier = [LookEra(from: 1, look: "short black hair", shares: [SharedUse(key: "varn", on: "chest of the surcoat")])]
        let now = [SharedUse(key: "domes", on: "coat buttons")]
        XCTAssertEqual(SharedDesignRules.shares(at: 2, current: now, since: 3, earlier: earlier), earlier[0].shares)
        XCTAssertEqual(SharedDesignRules.shares(at: 3, current: now, since: 3, earlier: earlier), now)
        XCTAssertEqual(SharedDesignRules.shares(at: 2, current: nil, since: nil, earlier: []), [])
        XCTAssertEqual(SharedDesignRules.shares(at: 1, current: now, since: 3, earlier: [LookEra(from: 1, look: "x")]), [],
                       "a look saved before designs existed shows none")
    }

    func testPictureWordsLeaveADesignLineAlone() {
        let line = SharedDesignRules.look("Grey stone gatehouse with a dark oak gate", designs: [(sigil, "the banners over the gate")])
        XCTAssertTrue(PictureWords.clean(line).contains("Banners over the gate: \(sigil)."), PictureWords.clean(line))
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
}
