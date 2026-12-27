import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A new story in a shared universe keeps the canon it was planted from, and a story started before that gets a
/// legacy planting. The update itself runs through the session (SessionPortsTests). Every name here is made up.
final class StoryPlantingTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("planting-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    static func universeFile(id: UUID, version: Int, mill: String, orla: String, picture: String,
                             extra: [WorldEntry] = []) throws -> Data {
        var m = UniverseManifest(title: "Hollow Fen")
        m.id = id
        m.version = version
        let world = World(entries: [WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: mill, common: true)] + extra)
        let guide = VisualGuide(style: "Ink and wash", entries: [
            VisualEntry(key: "orla", kind: "character", name: "Orla", look: orla, referenceImage: picture, sheet: true)])
        return try UniverseLibrary.pack(m, world: world, guide: guide, art: [picture: Data([137, 80, 78, 71, UInt8(truncatingIfNeeded: version)])])
    }

    func testANewStoryKeepsWhatItWasPlantedFrom() throws {
        let data = try Self.universeFile(id: UUID(), version: 3, mill: "A mill.", orla: "red coat", picture: "orla-3.png")
        let u = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)

        let p = try XCTUnwrap(store.savedPlanting(for: s))
        XCTAssertEqual(p.universe, u.id)
        XCTAssertEqual(p.universeVersion, 3)
        XCTAssertEqual(p.plantedArt, ["orla-3.png"])
        let base = try XCTUnwrap(store.baseCanon(for: s))
        XCTAssertEqual(base.world, store.world(for: s))
        XCTAssertEqual(base.looks, store.visualGuide(for: s))
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
    }

    /// Voices made for characters go when nothing names them, and never on a guess.
    func testVoicesStillNamedAnywhereAreFound() throws {
        let cast = UUID().uuidString, narrator = UUID().uuidString, undo = UUID().uuidString, seed = UUID().uuidString
        let aside = UUID().uuidString, unused = UUID().uuidString
        let ids: Set<String> = [cast, narrator, undo, seed, aside, unused]
        let u = try UniverseLibrary.install(try UniverseLibrary.open(
            try Self.universeFile(id: UUID(), version: 1, mill: "A mill.", orla: "red coat", picture: "orla-1.png")), store: store).universe
        try FileManager.default.createDirectory(at: store.seedDir(u), withIntermediateDirectories: true)
        store.store(["orla": VoiceProfile(engine: .custom, voice: seed)], store.seedDir(u).appendingPathComponent("voices.json"))
        var s = store.createStory(title: "Run", bible: "")
        let other = store.createStory(title: "Other", bible: "")
        store.saveVoices(["bo": VoiceProfile(engine: .custom, voice: cast)], for: s)
        s.narratorVoice = VoiceProfile(engine: .custom, voice: narrator)
        store.save(s)
        try Data("{ \"voice\": \"\(undo)\" }".utf8).write(to: store.plantingUndoURL(other))
        try Data("broken \(aside.lowercased())".utf8).write(to: store.dir(other).appendingPathComponent("voices.json.bad-1"))
        XCTAssertEqual(store.voicesNamed(among: ids), [cast, narrator, undo, seed, aside])

        store.delete(s)
        XCTAssertEqual(store.voicesNamed(among: ids), [undo, seed, aside])
        // Something that can't be read: no answer, so nothing is deleted.
        try FileManager.default.createDirectory(at: store.dir(other).appendingPathComponent("voices.json"), withIntermediateDirectories: true)
        XCTAssertNil(store.voicesNamed(among: ids))
    }

    func testAVoiceStillToBeMadeIsMadeForEachStoryAlone() throws {
        let made = VoiceProfile(engine: .custom, voice: UUID().uuidString)
        let waiting = VoiceProfile(engine: .custom, voice: UUID().uuidString, design: true, tries: 2)
        XCTAssertEqual(made.planted, made)
        XCTAssertNotEqual(waiting.planted.voice, waiting.voice)
        XCTAssertTrue(waiting.planted.isWaiting)
        XCTAssertNil(waiting.planted.tries)
        let u = try UniverseLibrary.install(try UniverseLibrary.open(
            try Self.universeFile(id: UUID(), version: 1, mill: "A mill.", orla: "red coat", picture: "orla-1.png")), store: store).universe
        store.store(["orla": waiting, "bo": made], store.seedDir(u).appendingPathComponent("voices.json"))
        let one = store.voices(for: store.createStory(title: "One", bible: "", universe: u))
        let two = store.voices(for: store.createStory(title: "Two", bible: "", universe: u))
        XCTAssertEqual(one["bo"], made)
        XCTAssertEqual(one["orla"]?.isWaiting, true)
        XCTAssertNotEqual(one["orla"]?.voice, two["orla"]?.voice)
    }

    func testAnOlderSavedVoiceOpensAndATablesCopyIsBare() throws {
        let old = Data(#"{"id":"00000000-0000-0000-0000-0000000000A1","name":"Low","kind":"designed","description":"a low voice","transcript":"Hello.","consent":false,"created":0}"#.utf8)
        var v = try JSONDecoder().decode(CustomVoice.self, from: old)
        XCTAssertNil(v.madeFor)
        v.madeFor = UUID()
        XCTAssertNil(v.untied.madeFor)
        let p = VoiceProfile(engine: .custom, voice: v.id.uuidString, speed: 1.1, style: "what the story hides")
        XCTAssertEqual(p.forTable, VoiceProfile(engine: .custom, voice: v.id.uuidString, speed: 1.1))
        let q = VoiceProfile(engine: .qwen3, voice: "Ryan", style: "weary")
        XCTAssertEqual(q.forTable, q)
    }

    func testAStoryStartedBeforePlantingsGetsALegacyOneWithoutABase() throws {
        let data = try Self.universeFile(id: UUID(), version: 1, mill: "A mill.", orla: "red coat", picture: "orla-1.png")
        let u = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
        let s = store.createStory(title: "Old run", bible: "", universe: u)
        for url in [store.plantingURL(s), store.baseWorldURL(s), store.baseLooksURL(s)] { try FileManager.default.removeItem(at: url) }

        XCTAssertTrue(store.universeUpdateWaiting(for: s))
        let p = try XCTUnwrap(store.planting(for: s))
        XCTAssertNil(p.universeVersion)
        XCTAssertNil(store.baseCanon(for: s))
        let saved = try XCTUnwrap(store.savedPlanting(for: s), "written on first open")
        XCTAssertEqual(saved.universe, u.id)
        XCTAssertNil(saved.universeVersion)
    }

    func testAStoryMovedToAnotherUniverseStartsOverTwoWay() throws {
        let a = try UniverseLibrary.install(try UniverseLibrary.open(
            Self.universeFile(id: UUID(), version: 2, mill: "A mill.", orla: "red coat", picture: "orla-a.png")), store: store).universe
        let b = try UniverseLibrary.install(try UniverseLibrary.open(
            Self.universeFile(id: UUID(), version: 5, mill: "A mill.", orla: "red coat", picture: "orla-b.png")), store: store).universe
        var s = store.createStory(title: "Wanderer", bible: "", universe: a)
        s.universeID = b.id
        store.save(s)
        XCTAssertTrue(store.universeUpdateWaiting(for: s))
        let p = try XCTUnwrap(store.planting(for: s))
        XCTAssertEqual(p.universe, b.id)
        XCTAssertNil(p.universeVersion)
        XCTAssertNil(store.baseCanon(for: s), "the first universe's canon is no base for the second")
        XCTAssertEqual(p.plantedArt, ["orla-a.png"], "swept once nothing uses it")
    }

    func testSharingAUniverseWithASeedLightsNoBadge() throws {
        let data = try Self.universeFile(id: UUID(), version: 3, mill: "A mill.", orla: "red coat", picture: "orla-3.png")
        let u = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(shared.manifest, from: s)

        XCTAssertNotEqual(store.libraryInfo(for: u)?.manifest.version, 3, "the file's own number has moved")
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
        let later = store.createStory(title: "Later run", bible: "", universe: u)
        XCTAssertEqual(store.savedPlanting(for: later)?.universeVersion, 3, "a new story records the seed's number")
        XCTAssertFalse(store.universeUpdateWaiting(for: later))
    }

    func testDeletingAUniverseLeavesItsStoriesWholeAndForgetsWhatTheyTook() throws {
        let id = UUID()
        func open(_ version: Int) throws -> UniverseLibrary.Opened {
            try UniverseLibrary.open(Self.universeFile(id: id, version: version, mill: "Mill \(version).", orla: "red coat", picture: "orla-\(version).png"))
        }
        let u = try UniverseLibrary.install(open(1), store: store).universe
        let s = store.createStory(title: "New run", bible: "# Bible", universe: u)
        XCTAssertEqual(HomeShelf.full(store: store, maySee: ChapterPages.everything).universes.map(\.news), [false])
        _ = try UniverseLibrary.install(open(2), store: store)
        XCTAssertEqual(HomeShelf.full(store: store, maySee: ChapterPages.everything).universes.map(\.news), [true])
        try Data("{}".utf8).write(to: store.plantingUndoURL(s))
        store.saveBaseNotes("Notes.", for: s)
        let looks = store.visualGuide(for: s), world = store.world(for: s)

        store.delete(u)

        let after = try XCTUnwrap(store.stories().first)
        XCTAssertNil(after.universeID)
        for url in [store.plantingURL(s), store.baseWorldURL(s), store.baseLooksURL(s), store.baseNotesURL(s), store.plantingUndoURL(s)] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), url.lastPathComponent)
        }
        XCTAssertNil(store.planting(for: after))
        XCTAssertEqual(store.visualGuide(for: after), looks)
        XCTAssertEqual(store.world(for: after), world)
        XCTAssertTrue(store.hasPicture("orla-1.png", in: after))
        XCTAssertTrue(store.universes().isEmpty)
    }

    /// What a story kept follows the universe it came from, wherever the story is now.
    func testDeletingAUniverseAfterItsStoriesMoved() throws {
        let a = try UniverseLibrary.install(try UniverseLibrary.open(
            Self.universeFile(id: UUID(), version: 2, mill: "A mill.", orla: "red coat", picture: "orla-a.png")), store: store).universe
        let b = store.createUniverse(name: "Made here")
        var gone = store.createStory(title: "Moved out", bible: "", universe: a)
        gone.universeID = nil
        store.save(gone)
        var moved = store.createStory(title: "Moved over", bible: "", universe: a)
        moved.universeID = b.id
        store.save(moved)

        store.delete(b)
        XCTAssertTrue(store.stories().allSatisfy { $0.universeID == nil })
        XCTAssertNotNil(store.baseCanon(for: moved), "the universe it came from is still here")
        XCTAssertEqual(store.savedPlanting(for: moved)?.universe, a.id)

        store.delete(a)
        for s in [gone, moved] {
            for url in [store.plantingURL(s), store.baseWorldURL(s), store.baseLooksURL(s), store.baseNotesURL(s)] {
                XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "\(s.title): \(url.lastPathComponent)")
            }
        }
        XCTAssertEqual(store.stories().count, 2)
    }

    func testAMovedStoryDoesntBringItsOldUniversesNews() {
        let a = store.createUniverse(name: "Before"), b = store.createUniverse(name: "After")
        var s = store.createStory(title: "Wanderer", bible: "", universe: a)
        var shelf = HomeShelf.titles(store: store)
        shelf.stories[0].universeNews = true
        XCTAssertEqual(HomeShelf.titles(store: store, before: shelf).universes.first { $0.id == a.id }?.news, true)
        s.universeID = b.id
        store.save(s)
        XCTAssertTrue(HomeShelf.titles(store: store, before: shelf).universes.allSatisfy { !$0.news })
    }

    func testStoriesWithoutASeededUniverseHaveNoPlanting() {
        let plain = store.createStory(title: "Alone", bible: "")
        XCTAssertNil(store.planting(for: plain))
        let own = store.createUniverse(name: "Made here")
        let inOwn = store.createStory(title: "Here", bible: "", universe: own)
        XCTAssertNil(store.planting(for: inOwn))
        XCTAssertFalse(store.universeUpdateWaiting(for: inOwn))
    }
}
