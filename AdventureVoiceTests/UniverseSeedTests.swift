import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The number a universe's seed carries (Engine/UniverseSeed.swift). Every name here is made up.
final class UniverseSeedTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!
    private let id = UUID()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func install(_ version: Int) throws -> UniverseMeta {
        let data = try StoryPlantingTests.universeFile(id: id, version: version, mill: "A mill, \(version).", orla: "red coat",
                                                       picture: "orla-\(version).png")
        return try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
    }

    func testAFileLeavesItsNumberWithTheSeed() throws {
        let u = try install(3)
        XCTAssertEqual(store.load(UniverseSeed.self, store.seedNoteURL(u))?.version, 3)
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertEqual(try install(4).id, u.id)
        XCTAssertEqual(store.seedNumber(u), 4, "an update brings its own number")
    }

    func testASeedFromAnOlderBuildUsesTheLibrarysNumber() throws {
        let u = try install(3)
        try FileManager.default.removeItem(at: store.seedNoteURL(u))
        XCTAssertEqual(store.seedNumber(u), 3)
    }

    /// Without a note the number is read from library.json, which a share changes: the note is written first.
    func testAShareWritesDownAnOlderSeedsNumberFirst() throws {
        let u = try install(3)
        try FileManager.default.removeItem(at: store.seedNoteURL(u))
        let s = store.createStory(title: "New run", bible: "", universe: u)
        XCTAssertEqual(store.savedPlanting(for: s)?.universeVersion, 3)

        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(shared.manifest, from: s)
        XCTAssertEqual(store.libraryInfo(for: u)?.manifest.id, shared.manifest.id)
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
    }

    func testAUniverseMadeHereHasNoSeedNumber() throws {
        let u = store.createUniverse(name: "Made here")
        let s = store.createStory(title: "Here", bible: "", universe: u)
        store.saveWorld(World(entries: [WorldEntry(id: "mill", kind: .place, name: "The mill", known: "A mill.", common: true)]), for: s)
        XCTAssertNil(store.seedNumber(u))
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Made here"))
        store.markExported(shared.manifest, from: s)
        XCTAssertNil(store.seedNumber(u), "a share makes no seed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.seedNoteURL(u).path))
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
    }
}
