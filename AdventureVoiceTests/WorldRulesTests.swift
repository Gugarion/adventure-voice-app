import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The world record's rules: designs found by following links, who sees what, the DM's patches and the free
/// checks. Every name here is made up.
final class WorldRulesTests: XCTestCase {
    private func sample() -> World {
        var w = World()
        w.entries = [
            WorldEntry(id: "stormcoast", kind: .land, name: "Stormcoast", known: "A windy coast of horse lords.", common: true,
                       links: [WorldLink(rel: .wears, to: "coast-clothing"), WorldLink(rel: .builtInStyle, to: "coast-stone")]),
            WorldEntry(id: "king-halvard", kind: .ruler, name: "King Halvard", known: "Rules the Stormcoast.", common: true,
                       links: [WorldLink(rel: .rules, to: "stormcoast")]),
            WorldEntry(id: "house-vane", kind: .house, name: "House Vane", aliases: ["the Vanes"], known: "Horse breeders of Galeford.",
                       secret: "Plans to betray the king.", revealed: true,
                       links: [WorldLink(rel: .swornTo, to: "king-halvard"), WorldLink(rel: .partOf, to: "stormcoast"),
                               WorldLink(rel: .flies, to: "vane-emblem"), WorldLink(rel: .wears, to: "vane-uniform")]),
            WorldEntry(id: "galeford", kind: .settlement, name: "Galeford", known: "A market town.", revealed: true,
                       links: [WorldLink(rel: .seatOf, to: "house-vane"), WorldLink(rel: .partOf, to: "stormcoast")]),
            WorldEntry(id: "guard", kind: .person, name: "Galeford guard", links: [WorldLink(rel: .serves, to: "house-vane")]),
            WorldEntry(id: "miller", kind: .person, name: "Odo the miller", known: "Grinds grain by the river.", revealed: true,
                       links: [WorldLink(rel: .memberOf, to: "stormcoast")]),
            WorldEntry(id: "vane-emblem", kind: .design, name: "Vane emblem", look: "a white rearing horse on deep blue", form: "emblem"),
            WorldEntry(id: "vane-uniform", kind: .design, name: "Vane guard uniform", look: "deep blue surcoat over grey mail", form: "clothing"),
            WorldEntry(id: "coast-clothing", kind: .design, name: "Stormcoast clothing", look: "undyed wool cloaks", form: "clothing"),
            WorldEntry(id: "coast-stone", kind: .design, name: "Stormcoast stonework", look: "pale grey stone, slate roofs", form: "building"),
            WorldEntry(id: "old-king", kind: .ruler, name: "King Osric", known: "Died of fever.",
                       knownBy: [WorldEntry.Knowing(character: "squire", version: "Was poisoned, people whisper.")], status: .dead),
        ]
        return w
    }

    // MARK: Designs

    func testGuardTakesTheHouseUniformAndEmblemNotTheRealmClothing() {
        let d = WorldRules.designs(for: "guard", in: sample())
        XCTAssertEqual(d.map(\.design), ["vane-emblem", "vane-uniform", "coast-stone"])
    }

    func testCommonFolkWearTheRealmClothing() {
        let d = WorldRules.designs(for: "miller", in: sample())
        XCTAssertEqual(d.map(\.design), ["coast-clothing", "coast-stone"])
    }

    func testOwnPlacementWinsAndInheritedOnesUseTheUsualPlace() {
        var w = sample()
        let i = w.entries.firstIndex { $0.id == "guard" }!
        w.entries[i].links.append(WorldLink(rel: .flies, to: "vane-emblem", on: "on the shield"))
        let d = WorldRules.designs(for: "guard", in: w)
        XCTAssertEqual(d.first, WorldRules.DesignUse(design: "vane-emblem", on: "on the shield"))
        let seat = WorldRules.designs(for: "galeford", in: w).first { $0.design == "vane-emblem" }
        XCTAssertNotNil(seat)
        XCTAssertNil(seat?.on)
    }

    func testHopsLimitStopsFarDesigns() {
        XCTAssertEqual(WorldRules.designs(for: "guard", in: sample(), hops: 1).map(\.design), ["vane-emblem", "vane-uniform"])
        XCTAssertEqual(WorldRules.designs(for: "guard", in: sample(), hops: 0).map(\.design), [])
    }

    func testRetiredDesignsAreSkipped() {
        var w = sample()
        let i = w.entries.firstIndex { $0.id == "vane-uniform" }!
        w.entries[i].status = .retired
        XCTAssertEqual(WorldRules.designs(for: "guard", in: w).map(\.design), ["vane-emblem", "coast-clothing", "coast-stone"])
    }

    // MARK: Who sees what

    func testPlayersNeverSeeSecretsOrUnrevealedEntries() {
        let seen = WorldRules.view(sample(), for: .player(character: "knight"))
        XCTAssertTrue(seen.allSatisfy { $0.secret == nil })
        XCTAssertNotNil(seen.first { $0.id == "house-vane" })
        XCTAssertNil(seen.first { $0.id == "guard" })          // not revealed
        XCTAssertNil(seen.first { $0.id == "old-king" })       // only the squire knows
    }

    func testACharacterSeesTheirOwnVersion() {
        let seen = WorldRules.view(sample(), for: .player(character: "squire"))
        XCTAssertEqual(seen.first { $0.id == "old-king" }?.text, "Was poisoned, people whisper.")
    }

    func testLinksNeverNameHiddenEntries() {
        let seen = WorldRules.view(sample(), for: .player(character: "knight"))
        let ids = Set(seen.map(\.id))
        XCTAssertTrue(seen.allSatisfy { $0.links.allSatisfy { ids.contains($0.to) } })
    }

    func testHostIsNotSpoiledUnlessTheyUnlockAnEntry() {
        let plain = WorldRules.view(sample(), for: .host(character: "knight", spoilers: []))
        XCTAssertNil(plain.first { $0.id == "house-vane" }?.secret)
        let unlocked = WorldRules.view(sample(), for: .host(character: "knight", spoilers: ["house-vane"]))
        XCTAssertEqual(unlocked.first { $0.id == "house-vane" }?.secret, "Plans to betray the king.")
    }

    func testOpenWorldShowsKnownTextButStillNoSecrets() {
        let seen = WorldRules.view(sample(), for: .player(character: "knight"), openWorld: true)
        XCTAssertNotNil(seen.first { $0.id == "guard" })
        XCTAssertTrue(seen.allSatisfy { $0.secret == nil })
    }

    func testDMSeesEverything() {
        let seen = WorldRules.view(sample(), for: .dm)
        XCTAssertEqual(seen.count, sample().entries.count)
        XCTAssertEqual(seen.first { $0.id == "house-vane" }?.secret, "Plans to betray the king.")
    }

    // MARK: Patches

    func testPatchChangesOnlyTheFieldsGiven() {
        let p = WorldRules.Patch(id: "galeford", known: "A market town with a new bridge.")
        let (w, issues) = WorldRules.apply([p], to: sample(), by: .dm, chapter: 3)
        XCTAssertTrue(issues.isEmpty)
        let e = w.entry("galeford")!
        XCTAssertEqual(e.known, "A market town with a new bridge.")
        XCTAssertEqual(e.links.count, 2)
        XCTAssertEqual(e.lastChapter, 3)
    }

    func testEmptyingAFieldIsRefusedAndRetiringNeedsAReason() {
        var (w, issues) = WorldRules.apply([WorldRules.Patch(id: "galeford", known: "  ")], to: sample(), by: .dm, chapter: 2)
        XCTAssertEqual(w.entry("galeford")?.known, "A market town.")
        XCTAssertEqual(issues.count, 1)
        (w, issues) = WorldRules.apply([WorldRules.Patch(id: "galeford", retire: "")], to: w, by: .dm, chapter: 2)
        XCTAssertFalse(w.entry("galeford")!.isRetired)
        (w, issues) = WorldRules.apply([WorldRules.Patch(id: "galeford", retire: "Burned down in chapter 2")], to: w, by: .dm, chapter: 2)
        XCTAssertTrue(w.entry("galeford")!.isRetired)
        XCTAssertEqual(w.entry("galeford")?.retiredBecause, "Burned down in chapter 2")
    }

    func testHostRulingsAreLockedAgainstTheDM() {
        var (w, _) = WorldRules.apply([WorldRules.Patch(id: "miller", known: "Grinds grain and keeps bees.")], to: sample(), by: .host, chapter: 2)
        XCTAssertEqual(w.entry("miller")?.tier, .locked)
        let issues: [WorldRules.Issue]
        (w, issues) = WorldRules.apply([WorldRules.Patch(id: "miller", known: "A baker.")], to: w, by: .dm, chapter: 2)
        XCTAssertEqual(w.entry("miller")?.known, "Grinds grain and keeps bees.")
        XCTAssertEqual(issues.count, 1)
    }

    func testPlayerStatementsAreClaimsUntilTheDMConfirms() {
        let claim = WorldRules.Patch(id: "uncle", kind: .person, name: "Lord Bram", known: "The knight's uncle, a lord of the coast.")
        var (w, _) = WorldRules.apply([claim], to: sample(), by: .player, chapter: 2)
        XCTAssertEqual(w.entry("uncle")?.tier, .claim)
        (w, _) = WorldRules.apply([WorldRules.Patch(id: "uncle", confirm: true)], to: w, by: .dm, chapter: 3)
        XCTAssertEqual(w.entry("uncle")?.tier, .canon)
    }

    func testDesignLooksAreLockedOnceWritten() {
        let (w, issues) = WorldRules.apply([WorldRules.Patch(id: "vane-emblem", look: "a black horse")], to: sample(), by: .dm, chapter: 2)
        XCTAssertEqual(w.entry("vane-emblem")?.look, "a white rearing horse on deep blue")
        XCTAssertEqual(issues.count, 1)
    }

    func testNewEntriesNeedAKindAndANameAndLinksMustExist() {
        var (w, issues) = WorldRules.apply([WorldRules.Patch(id: "mystery")], to: sample(), by: .dm, chapter: 2)
        XCTAssertNil(w.entry("mystery"))
        XCTAssertEqual(issues.count, 1)
        let tower = WorldRules.Patch(id: "tower", kind: .place, name: "Grey Tower",
                                     addLinks: [WorldLink(rel: .locatedIn, to: "galeford"), WorldLink(rel: .locatedIn, to: "nowhere")])
        (w, issues) = WorldRules.apply([tower], to: w, by: .dm, chapter: 2)
        XCTAssertEqual(w.entry("tower")?.links.map(\.to), ["galeford"])
        XCTAssertEqual(issues.count, 1)
    }

    func testKnownByIsMergedPerCharacter() {
        let p = WorldRules.Patch(id: "old-king", knownBy: [WorldEntry.Knowing(character: "squire", version: nil),
                                                            WorldEntry.Knowing(character: "knight", version: "Fell from his horse.")])
        let (w, _) = WorldRules.apply([p], to: sample(), by: .dm, chapter: 2)
        XCTAssertEqual(w.entry("old-king")?.knownBy.count, 2)
        XCTAssertNil(w.entry("old-king")?.knownBy.first { $0.character == "squire" }?.version)
    }

    // MARK: Checks

    func testDuplicateNamesAndMissingLinksAreFound() {
        var w = sample()
        w.entries.append(WorldEntry(id: "vane-2", kind: .house, name: "The Vanes", links: [WorldLink(rel: .swornTo, to: "ghost-king")]))
        let issues = WorldRules.check(w)
        XCTAssertTrue(issues.contains { $0.message.contains("vane-2 and house-vane") })
        XCTAssertTrue(issues.contains { $0.message.contains("ghost-king") })
        XCTAssertTrue(WorldRules.check(sample()).isEmpty)
    }

    func testDepartedCharactersNamedInNarrationAreFlagged() {
        let hits = WorldRules.departedNamed(in: "King Osric steps out of the shadows and speaks.", world: sample())
        XCTAssertEqual(hits.map(\.id), ["old-king"])
        XCTAssertTrue(WorldRules.departedNamed(in: "The kingdom of Osricland.", world: sample()).isEmpty)
    }

    func testNamesMatchWholeWordsAliasesAndAccents() {
        let found = WorldRules.named(in: "The vanes ride to GALEFORD.", world: sample()).map(\.id)
        XCTAssertEqual(Set(found), ["house-vane", "galeford"])
        XCTAssertEqual(WorldRules.fold("  The  Grey Tower "), "grey tower")
    }

    // MARK: Old stories

    func testMigrationTurnsLoreAndGuideIntoLinkedEntries() {
        let guide = [
            VisualEntry(key: "rowan", kind: "character", name: "Rowan", look: "tall, red hair", referenceImage: nil, voice: nil,
                        species: "hill-folk", shares: [SharedUse(key: "elm-crest", on: "on the cloak")]),
            VisualEntry(key: "hill-folk", kind: "species", name: "Hill folk", look: "short and broad", referenceImage: nil, voice: nil),
            VisualEntry(key: "elm-crest", kind: "design", name: "Elm crest", look: "a green elm leaf", referenceImage: nil, voice: nil, form: "emblem"),
            VisualEntry(key: "mill", kind: "place", name: "The Mill", look: "a stone mill", referenceImage: nil, voice: nil),
        ]
        let lore = [LoreEntry(term: "Rowan", description: "A wandering bard.", key: "rowan"),
                    LoreEntry(term: "The Long Frost", description: "A winter that lasted three years.")]
        let w = WorldRules.migrate(lore: lore, guide: guide)
        XCTAssertEqual(w.entry("rowan")?.kind, .person)
        XCTAssertEqual(w.entry("rowan")?.known, "A wandering bard.")
        XCTAssertTrue(w.entry("rowan")!.revealed)
        XCTAssertEqual(w.entry("rowan")?.links, [WorldLink(rel: .memberOf, to: "hill-folk"), WorldLink(rel: .flies, to: "elm-crest", on: "on the cloak")])
        XCTAssertEqual(w.entry("elm-crest")?.kind, .design)
        XCTAssertEqual(w.entry("long-frost")?.known, "A winter that lasted three years.")
        XCTAssertTrue(WorldRules.check(w).isEmpty)
    }

    // MARK: Designs from the visual guide

    func testGuideDesignsBecomeWorldDesignsAndPassDownTheHierarchy() {
        // A story started on 2.0: the DM saved the realm, a house and a knight with update_world, and the
        // designs with save_looks. Without the sync the knight inherited nothing.
        var w = World()
        w.entries = [
            WorldEntry(id: "realm", kind: .realm, name: "Kingdom of Brennmark"),
            WorldEntry(id: "house-ash", kind: .house, name: "House Ash", links: [WorldLink(rel: .swornTo, to: "realm")]),
            WorldEntry(id: "knight", kind: .person, name: "Ser Ione", links: [WorldLink(rel: .serves, to: "house-ash")]),
        ]
        XCTAssertTrue(WorldRules.designs(for: "knight", in: w).isEmpty)
        let designs = [WorldRules.GuideDesign(key: "ash-sigil", name: "Ash sigil", form: "emblem"),
                       WorldRules.GuideDesign(key: "ash-livery", name: "Ash livery", form: "clothing"),
                       WorldRules.GuideDesign(key: "realm-stone", name: "Brennmark stone", form: "building")]
        // The house is world-only, so it gets its sigil and livery from update_world links, which now may name designs.
        var synced = WorldRules.syncDesigns(designs, uses: [], in: w)
        XCTAssertEqual(synced.entry("ash-sigil")?.kind, .design)
        XCTAssertEqual(synced.entry("ash-livery")?.form, "clothing")
        let patch = WorldRules.Patch(id: "house-ash", addLinks: [WorldLink(rel: .flies, to: "ash-sigil"), WorldLink(rel: .wears, to: "ash-livery")])
        let applied = WorldRules.apply([patch], to: synced, by: .dm, chapter: 1)
        XCTAssertTrue(applied.issues.isEmpty)
        synced = applied.world
        XCTAssertEqual(WorldRules.designs(for: "knight", in: synced).map(\.design), ["ash-sigil", "ash-livery"])
        // A guide entry that shares a design gets the link by the design's form.
        let more = WorldRules.syncDesigns(designs, uses: [(key: "realm", shares: [SharedUse(key: "realm-stone")])], in: synced)
        XCTAssertEqual(more.entry("realm")?.links.last, WorldLink(rel: .builtInStyle, to: "realm-stone"))
        // Running it again changes nothing, and an entry's own placement is kept.
        XCTAssertEqual(WorldRules.syncDesigns(designs, uses: [(key: "realm", shares: [SharedUse(key: "realm-stone")])], in: more), more)
    }

    func testADesignLinkMustPointAtADesign() {
        let w = sample()
        let bad = WorldRules.apply([WorldRules.Patch(id: "guard", addLinks: [WorldLink(rel: .wears, to: "miller")])], to: w, by: .dm, chapter: 1)
        XCTAssertEqual(bad.issues.count, 1)
        XCTAssertEqual(bad.world, w)
        // An id clash with a guide design leaves the other entry alone.
        let clash = WorldRules.syncDesigns([WorldRules.GuideDesign(key: "miller", name: "Mill sign", form: "emblem")], uses: [], in: w)
        XCTAssertEqual(clash.entry("miller")?.kind, .person)
    }

    func testWornByUsesTheShortWordsForLinks() {
        // worn_by says "member" and "part"; the links are "member of" and "part of".
        var w = sample()
        w.entries.append(WorldEntry(id: "cousin", kind: .person, name: "Vane cousin", links: [WorldLink(rel: .memberOf, to: "house-vane")]))
        let worn: (String) -> [String]? = { $0 == "vane-uniform" ? ["serves", "member"] : nil }
        XCTAssertTrue(WorldRules.designs(for: "cousin", in: w, wornBy: worn).contains { $0.design == "vane-uniform" })
        XCTAssertFalse(WorldRules.designs(for: "galeford", in: w, wornBy: worn).contains { $0.design == "vane-uniform" },
                       "the house's seat flies its banner but doesn't wear its uniform")
    }
}
