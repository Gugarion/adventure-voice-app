import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The words on a universe's page. Every name here is made up.
final class UniversePagesTests: XCTestCase {
    func testSaysWhereAUniverseCameFrom() {
        XCTAssertEqual(UniversePages.from(nil, official: false), "Yours")
        var m = UniverseManifest(title: "Ashen Vale")
        XCTAssertEqual(UniversePages.from(LibraryInfo(manifest: m, own: true), official: true), "Yours", "one made from ours is the player's")
        XCTAssertEqual(UniversePages.from(LibraryInfo(manifest: m), official: true), "Official")
        for pen in [nil, "  ", "Adventure Together", "The ADVENTURE-Together team", "Official"] {
            m.penName = pen
            XCTAssertEqual(UniversePages.from(LibraryInfo(manifest: m), official: false), "Shared with you", pen ?? "none")
        }
        m.penName = "Vale Maker"
        XCTAssertEqual(UniversePages.from(LibraryInfo(manifest: m), official: false), "From Vale Maker")
        m.basedOn = [.init(id: UUID(), version: 1, title: "First Vale", penName: nil), .init(id: UUID(), version: 2, title: "Second Vale", penName: nil)]
        XCTAssertEqual(UniversePages.from(LibraryInfo(manifest: m, own: true), official: false), "Yours, based on Second Vale")
    }

    func testFactsAndCounts() {
        XCTAssertEqual(UniversePages.facts(from: "Official", fanWorld: true, stories: 2), "Official · Fan world · 2 stories")
        XCTAssertEqual(UniversePages.facts(from: "Yours", fanWorld: false, stories: 0), "Yours · No stories yet")
        XCTAssertNil(UniversePages.hiddenLine(0))
        XCTAssertEqual(UniversePages.hiddenLine(1), "1 thing stays hidden until a story reveals it.")
        XCTAssertEqual(UniversePages.hiddenLine(4), "4 things stay hidden until a story reveals them.")
    }

    func testACardsLine() {
        XCTAssertEqual(UniversePages.facts(from: nil, fanWorld: false, stories: 1), "1 story")
        XCTAssertEqual(UniversePages.line(blurb: "A cold coast. In full.", notes: "Notes."), "A cold coast.")
        XCTAssertEqual(UniversePages.line(blurb: "", notes: "# Vale\n\nA misty valley. More."), "A misty valley.")
        let onlyVault = StoryText.playerView(of: "## Universe Vault\nThe cult is real.")
        XCTAssertNil(UniversePages.line(blurb: "", notes: onlyVault))
    }

    func testFirstSentence() {
        XCTAssertEqual(UniversePages.firstSentence("A misty valley. Nobody leaves it."), "A misty valley.")
        XCTAssertEqual(UniversePages.firstSentence("Old St. Orrin's bell. It rings."), "Old St. Orrin's bell.")
        XCTAssertEqual(UniversePages.firstSentence("The wall is 3.5 metres high. It leans."), "The wall is 3.5 metres high.")
        XCTAssertEqual(UniversePages.firstSentence("They all said \u{201C}Run!\u{201D} and ran.\nThen dark."), "They all said \u{201C}Run!\u{201D}")
        XCTAssertEqual(UniversePages.firstSentence("He met Dr. Vane and J. Reed at the quay. It rained."), "He met Dr. Vane and J. Reed at the quay.")
        XCTAssertEqual(UniversePages.firstSentence("no stop at all"), "no stop at all")
        XCTAssertEqual(UniversePages.firstSentence("Misty."), "Misty.")
        XCTAssertNil(UniversePages.firstSentence("  \n"))
        XCTAssertNil(UniversePages.firstSentence("..."))
    }

    func testOpeningParagraphPassesOverHeadingsAndLists() {
        XCTAssertEqual(UniversePages.openingParagraph("# Vale\n\n- a list\n1. first\n---\nA **misty** valley\nin the north.\n\nMore."),
                       "A misty valley in the north.")
        XCTAssertEqual(UniversePages.openingParagraph("12 lords rule here.\n# Next"), "12 lords rule here.")
        XCTAssertNil(UniversePages.openingParagraph("# Vale\n\n| a | b |\n> said\n"))
        XCTAssertNil(UniversePages.openingParagraph(""))
        XCTAssertEqual(UniversePages.about(blurb: " All of it. In full. ", notes: "Notes."), "All of it. In full.")
        XCTAssertEqual(UniversePages.about(blurb: " ", notes: "# Vale\nNotes."), "Notes.")
        XCTAssertNil(UniversePages.about(blurb: "", notes: "# Vale\n"))
    }

    func testCardsComeInOrderAndOnlyWhatStillStands() {
        let world = World(entries: [
            WorldEntry(id: "maren", kind: .person, name: "Maren Oake", known: "Keeps the ferry."),
            WorldEntry(id: "town", kind: .settlement, name: "Underwharf", known: ""),
            WorldEntry(id: "bram", kind: .ruler, name: "Lord Bram", known: "The old lord.", status: .dead),
            WorldEntry(id: "ferrow", kind: .house, name: "House Ferrow", known: "Owns the quay."),
            WorldEntry(id: "heron", kind: .creature, name: "Salt heron", known: "A tall grey bird."),
            WorldEntry(id: "lamp", kind: .item, name: "First lantern", known: "Still lit."),
            WorldEntry(id: "coast", kind: .land, name: "Cold coast", known: "It never thaws."),
        ])
        let people = UniversePages.cards(.people, world: world, looks: [], pictures: [], has: { _ in true })
        XCTAssertEqual(people.map(\.name), ["Salt heron", "House Ferrow", "Maren Oake"])
        let places = UniversePages.cards(.places, world: world, looks: [], pictures: [], has: { _ in true })
        XCTAssertEqual(places.map(\.name), ["Cold coast", "Underwharf"])
        XCTAssertNil(places[1].line)
    }

    func testAPictureIsTheEntrysOwnThenAKeptViewThenTheLooks() {
        var look = VisualEntry(key: "gate-look", kind: "place", name: "The Salt Gate", look: "a sea gate")
        look.referenceImage = "gate.png"
        look.plates = [
            Plate(id: "pl-1", role: .view, file: "draft.png", lookHash: "x", draft: true, engine: PlateRules.pcEngine, kept: Date()),
            Plate(id: "pl-2", role: .view, file: "view.png", lookHash: "x", engine: PlateRules.pcEngine, kept: Date())]
        let gate = WorldEntry(id: "gate", kind: .place, name: "The Salt Gate", picture: "own.png")
        func picture(_ open: Set<String>, missing: String? = nil) -> String? {
            UniversePages.cards(.places, world: World(entries: [gate]), looks: [look], pictures: open, has: { $0 != missing }).first?.picture
        }
        let all: Set<String> = ["own.png", "draft.png", "view.png", "gate.png"]
        XCTAssertEqual(picture(all), "own.png")
        XCTAssertEqual(picture(all, missing: "own.png"), "view.png")
        XCTAssertEqual(picture(["gate.png", "draft.png"]), "gate.png")
        XCTAssertNil(picture([]))                       // a picture the filter left out is never shown
    }

    /// The page looks looks up by an index: it must find what NamePages finds.
    func testLooksAreFoundAsOnANamesPage() {
        func look(_ key: String, _ name: String, kind: String = "character") -> VisualEntry {
            var v = VisualEntry(key: key, kind: kind, name: name, look: "")
            v.referenceImage = key + ".png"
            return v
        }
        let looks = [look("sign", "Maren", kind: SharedDesignRules.kind), look("b", "The Ferrywoman"), look("a", "maren"), look("a", "Again"), look("ferry", "Elsewhere")]
        let entries = [WorldEntry(id: "x", kind: .person, name: "Maren", aliases: ["The Ferrywoman"]),
                       WorldEntry(id: "ferry", kind: .person, name: "Maren"), WorldEntry(id: "a", kind: .person, name: "Nobody"),
                       WorldEntry(id: "z", kind: .person, name: "Stranger")]
        let cards = UniversePages.cards(.people, world: World(entries: entries), looks: looks,
                                        pictures: Set(looks.compactMap(\.referenceImage)), has: { _ in true })
        XCTAssertEqual(cards.map(\.picture), entries.map { NamePages.look(for: $0, in: looks)?.referenceImage })
        XCTAssertEqual(cards.map(\.picture), ["b.png", "ferry.png", "a.png", nil])
    }

    func testHiddenCountLeavesOutOpenEntriesAndDesigns() {
        let open = World(entries: [WorldEntry(id: "house", kind: .house, name: "House Ferrow")])
        let sealed = [WorldEntry(id: "house", kind: .house, name: "House Ferrow", secret: "Bankrupt."),
                      WorldEntry(id: "cult", kind: .faction, name: "The Quiet Hand"),
                      WorldEntry(id: "sign", kind: .design, name: "Quiet Hand sign")]
        XCTAssertEqual(UniversePages.hiddenCount(open: open, sealed: sealed), 1)
    }
}
