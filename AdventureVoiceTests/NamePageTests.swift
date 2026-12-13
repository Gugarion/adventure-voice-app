import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A name's page joins the world entry, the look and the players: by key first, then by name or other name.
/// Every name here is made up.
final class NamePageTests: XCTestCase {
    private let guide = [
        VisualEntry(key: "kit", kind: "character", name: "Kit", look: "short"),
        VisualEntry(key: "harbour-look", kind: "place", name: "the Harbour", look: "grey stone"),
        VisualEntry(key: "lantern-arms", kind: SharedDesignRules.kind, name: "Lantern arms", look: "a lantern"),
    ]

    private func world() -> World {
        var w = World()
        w.entries = [
            WorldEntry(id: "kit", kind: .person, name: "Kit", known: "A ferryman."),
            WorldEntry(id: "harbour", kind: .place, name: "Saltmouth Harbour", aliases: ["The Harbour"], known: "Busy."),
            WorldEntry(id: "lantern-arms", kind: .design, name: "Lantern arms", known: ""),
            WorldEntry(id: "arms-house", kind: .house, name: "House Lantern", aliases: ["Lantern arms"], known: ""),
        ]
        return w
    }

    func testByKeyThenByName() {
        let w = world()
        XCTAssertEqual(NamePages.look(for: w.entry("kit")!, in: guide)?.key, "kit", "same key")
        XCTAssertEqual(NamePages.look(for: w.entry("harbour")!, in: guide)?.key, "harbour-look", "by another name, any case")
        XCTAssertEqual(NamePages.entry(for: guide[1], in: w)?.id, "harbour")
        XCTAssertEqual(NamePages.entry(for: guide[0], in: w)?.id, "kit")
    }

    func testADesignOnlyMatchesItsOwnEntry() {
        let w = world()
        XCTAssertEqual(NamePages.entry(for: guide[2], in: w)?.id, "lantern-arms")
        XCTAssertNil(NamePages.look(for: w.entry("arms-house")!, in: guide), "a house named like a design isn't its look")
    }

    func testPlayers() {
        var ana = PartyPlayer(name: "Ana"); ana.character = "Kit"
        var ben = PartyPlayer(name: "Ben"); ben.character = "Someone else"; ben.characterKey = "kit"
        var cy = PartyPlayer(name: "Cy"); cy.character = "Mo"
        let found = NamePages.players(key: "kit", names: ["kit"], in: [ana, ben, cy]).map(\.name)
        XCTAssertEqual(found, ["Ana", "Ben"])
        XCTAssertEqual(NamePages.look(of: ana, in: guide)?.key, "kit")
        XCTAssertNil(NamePages.look(of: cy, in: guide))
    }

    func testOwnCard() {
        let card = WorldCard(id: "kit", kind: "person", name: "Kit", aliases: ["Kitto"], text: "")
        XCTAssertTrue(NamePages.isOwn(card, character: "kitto"))
        XCTAssertFalse(NamePages.isOwn(card, character: ""))
    }

    /// A character's photo has one place: its name's page (decision record §3d). No other screen sets or sends it.
    func testThePhotoHasOnePlace() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdventureVoice/Views")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            throw XCTSkip("The app's source isn't next to the tests here.")
        }
        var found: Set<String> = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains("setPhoto(") || text.contains(".characterPhoto(") { found.insert(url.lastPathComponent) }
        }
        if found.isEmpty { throw XCTSkip("The views aren't next to the tests here.") }
        XCTAssertEqual(found, ["NamePageViews.swift"])
    }
}
