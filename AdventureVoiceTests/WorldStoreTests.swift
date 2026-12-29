import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The world record kept with a story, and an older story's lore glossary moved over to it without losing
/// anything. Stories, names and files are made up.
final class WorldStoreTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("world-\(UUID().uuidString)")
        store = StoryStore(root: folder)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A story folder as an older build left it: lore.json beside its looks, with a painted lore picture.
    private func oldStory() throws -> StoryMeta {
        let story = store.createStory(title: "The Lantern Road", bible: "# The Lantern Road")
        let visual = #"""
        {"format":3,"style":"Painterly","entries":[
          {"key":"kit","kind":"character","name":"Kit","traits":[{"key":"clothing","text":"red coat"}],"referenceImage":"kit.png"},
          {"key":"lark-crest","kind":"design","name":"Lark crest","traits":[{"key":"look","text":"a blue lark"}],"form":"emblem"},
          {"key":"mill","kind":"place","name":"The Mill","traits":[{"key":"look","text":"a stone mill"}],"shares":[{"key":"lark-crest"}]}
        ]}
        """#
        let lore = #"""
        [{"id":"5C3E9A8E-0D1B-4C4B-9B53-1F2A3B4C5D6E","term":"Kit","description":"A ferryman.","key":"kit","updated":"2026-01-02T03:04:05Z"},
         {"term":"The Long Frost","aliases":["the Frost"],"description":"A winter that lasted three years.","picture":"lore-frost.png"},
         {"term":"Old Ford"}]
        """#
        try Data(visual.utf8).write(to: store.dir(story).appendingPathComponent(LookFile.story))
        try Data(lore.utf8).write(to: store.loreURL(for: story))
        return story
    }

    func testAnOlderStoryMovesOverOnceAndKeepsEverything() throws {
        let story = try oldStory()
        let world = store.world(for: story)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.loreURL(for: story).path), "lore.json goes once the world has it")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.worldURL(for: story).path))
        XCTAssertEqual(world.entry("kit")?.known, "A ferryman.")
        XCTAssertEqual(world.entry("kit")?.kind, .person)
        XCTAssertEqual(world.entry("kit")?.picture, "kit.png")
        XCTAssertEqual(world.entry("long-frost")?.aliases, ["the Frost"])
        XCTAssertEqual(world.entry("long-frost")?.picture, "lore-frost.png")
        XCTAssertTrue(world.entry("long-frost")?.revealed ?? false)          // the glossary was already shown to players
        XCTAssertNotNil(world.entry("old-ford"))
        XCTAssertEqual(world.entry("mill")?.links, [WorldLink(rel: .flies, to: "lark-crest")])
        // Read again (the app opened later): the same world, nothing moved twice.
        XCTAssertEqual(StoryStore(root: folder).world(for: story), world)
        // Players see what they saw before, through the world now.
        let cards = WorldWire.cards(world, for: .player(character: "mira"), openWorld: false)
        XCTAssertEqual(Set(cards.map(\.name)), ["Kit", "The Long Frost", "Old Ford"])
    }

    func testLoreBroughtBackLaterOnlyAddsWhatsMissing() throws {
        let story = try oldStory()
        var world = store.world(for: story)
        world.entries[0].known = "A ferryman who owes money."            // changed since the move
        store.saveWorld(world, for: story)
        // A backup or a synced copy from an older build puts lore.json back.
        let back = #"[{"term":"Kit","description":"A ferryman.","key":"kit"},{"term":"Salt Gate","description":"A sea wall."}]"#
        try Data(back.utf8).write(to: store.loreURL(for: story))
        let merged = store.world(for: story)
        XCTAssertEqual(merged.entry("kit")?.known, "A ferryman who owes money.")
        XCTAssertEqual(merged.entry("salt-gate")?.known, "A sea wall.")
        XCTAssertEqual(merged.entries.count, world.entries.count + 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.loreURL(for: story).path))
    }

    func testLoreStaysWhenTheWorldCantBeRead() throws {
        let story = try oldStory()
        try Data("not json".utf8).write(to: store.worldURL(for: story))
        _ = store.world(for: story)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.loreURL(for: story).path), "never lose the lore")
        // The unreadable world was kept aside, and the next open moves the lore over.
        let again = store.world(for: story)
        XCTAssertEqual(again.entry("kit")?.known, "A ferryman.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.loreURL(for: story).path))
    }

    func testAStoryWithNoLoreHasNoWorld() {
        let story = store.createStory(title: "The Salt Gate", bible: "")
        XCTAssertTrue(store.world(for: story).entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.worldURL(for: story).path), "nothing written for nothing")
    }

    func testAnOlderRestorePointPutsBackItsLoreAsAWorld() throws {
        let json = #"""
        {"id":"5C3E9A8E-0D1B-4C4B-9B53-1F2A3B4C5D6E","created":0,"label":"Kit: I wait","sent":"I wait",
         "story":{"title":"The Lantern Road"},"messageCount":2,"bible":"abc","party":{"players":[]},
         "guide":{"style":"","entries":[]},"lore":[{"term":"Old Ford","description":"A crossing."}],
         "pronunciations":[],"illustrations":[],"hostNotes":[],"actors":[]}
        """#
        let d = JSONDecoder()
        let point = try d.decode(RestorePoint.self, from: Data(json.utf8))
        XCTAssertNil(point.world)
        XCTAssertEqual(point.worldToRestore?.entry("old-ford")?.known, "A crossing.")
    }

    func testSpoilersStayWithTheStory() {
        let story = store.createStory(title: "The Salt Gate", bible: "")
        XCTAssertTrue(store.worldSpoilers(for: story).isEmpty)
        store.saveWorldSpoilers(["gate"], for: story)
        XCTAssertEqual(StoryStore(root: folder).worldSpoilers(for: story), ["gate"])
    }
}
