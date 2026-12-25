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

    /// The first share moves library.json to the player's own number 1, the second to 2: the seed stays at 3.
    func testASecondShareLeavesTheSeedsNumberAlone() throws {
        let u = try install(3)
        let s = store.createStory(title: "New run", bible: "", universe: u)
        for number in 1...2 {
            let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
            store.markExported(shared.manifest, from: s)
            XCTAssertEqual(store.libraryInfo(for: u)?.manifest.version, number)
            XCTAssertEqual(store.seedNumber(u), 3)
            XCTAssertEqual(store.load(UniverseSeed.self, store.seedNoteURL(u))?.version, 3)
            XCTAssertFalse(store.universeUpdateWaiting(for: s))
        }
    }

    /// An older build shared it, so there's no note: the file the share was based on still tells the number.
    func testASeedSharedByAnOlderBuildTakesTheNumberOfTheFileBehindIt() throws {
        let u = try install(3)
        let s = store.createStory(title: "New run", bible: "", universe: u)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(shared.manifest, from: s)
        try FileManager.default.removeItem(at: store.seedNoteURL(u))
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertFalse(store.universeUpdateWaiting(for: s))

        let again = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(again.manifest, from: s)
        XCTAssertEqual(store.load(UniverseSeed.self, store.seedNoteURL(u))?.version, 3)
    }

    /// An older build planted update 4 and knew nothing of the note, which still says 3.
    func testANoteLeftBehindByAnOlderBuildIsPutRight() throws {
        let u = try install(3)
        let s = store.createStory(title: "New run", bible: "", universe: u)
        _ = try install(4)
        store.saveSeedNote(UniverseSeed(version: 3, made: Date()), for: u)
        XCTAssertEqual(store.seedNumber(u), 4)
        XCTAssertTrue(store.universeUpdateWaiting(for: s), "the story has update 3")

        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(shared.manifest, from: s)
        XCTAssertEqual(store.seedNumber(u), 4)
        XCTAssertTrue(store.universeUpdateWaiting(for: s))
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
