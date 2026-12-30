import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Looks saved before a people's varying details were taken out of its shared words: they read repaired, their files
/// stay as they are until the next save, and a copy of the first one is kept. Every name here is made up.
final class KindReadTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("kinds-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// As build 70 saved it, with a line-up painted and approved from the words as they were.
    private func old() -> VisualGuide {
        var e = VisualEntry(key: "sillari", kind: KindRules.kind, name: "Sillari",
                            traits: [LookTrait(key: LookFacts.prose, text: "Tall people with silver hair")],
                            card: KindCard(mustShow: ["long ears", "olive skin"], varies: ["hair": "silver or black", "skin": "olive or moss"]))
        e.plates = [Plate(id: "pl-1", role: .lineup, file: "lineup.jpg", lookHash: e.pictureHash, engine: PlateRules.pcEngine,
                          kept: Date(timeIntervalSince1970: 0))]
        e.approved = [PictureMark(file: "lineup.jpg", lookHash: e.pictureHash, date: Date(timeIntervalSince1970: 0))]
        return VisualGuide(style: "Ink and wash", entries: [e, member("Green eyes")])
    }

    private func member(_ look: String, more: [LookTrait] = []) -> VisualEntry {
        var m = VisualEntry(key: "ana", kind: "character", name: "Ana", traits: [LookTrait(key: LookFacts.prose, text: look)] + more)
        m.species = "sillari"
        return m
    }

    private func url(_ s: StoryMeta, _ name: String) -> URL { store.dir(s).appendingPathComponent(name) }

    private func storyWithOldLooks() throws -> StoryMeta {
        let s = store.createStory(title: "Run", bible: "")
        store.store(old(), url(s, LookFile.story))
        return s
    }

    func testAnOldFileReadsRepairedAndIsNotWritten() throws {
        let s = try storyWithOldLooks()
        let file = try Data(contentsOf: url(s, LookFile.story))
        let read = store.visualGuide(for: s)
        let e = try XCTUnwrap(read.entry("sillari"))
        XCTAssertEqual(e.look, "Tall people")
        XCTAssertEqual(e.card?.mustShow, ["long ears"])
        XCTAssertEqual(read, store.visualGuide(for: s))
        XCTAssertEqual(read, read.settled())
        XCTAssertEqual(try Data(contentsOf: url(s, LookFile.story)), file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url(s, LookFile.beforeMoves).path))
    }

    func testTheFileAsItWasIsKeptOnceBeforeTheFirstSave() throws {
        let s = try storyWithOldLooks()
        let file = try Data(contentsOf: url(s, LookFile.story))
        var guide = store.visualGuide(for: s)
        store.saveVisualGuide(guide, for: s)
        XCTAssertEqual(try Data(contentsOf: url(s, LookFile.beforeMoves)), file)
        XCTAssertEqual(store.visualGuide(for: s), guide)

        // An older copy syncs in: it reads the same, and the first copy stays.
        var other = old()
        other.style = "Oils"
        store.store(other, url(s, LookFile.story))
        XCTAssertEqual(store.visualGuide(for: s).entries, guide.entries)
        guide.style = "Oils"
        store.saveVisualGuide(guide, for: s)
        XCTAssertEqual(try Data(contentsOf: url(s, LookFile.beforeMoves)), file)
    }

    func testACopyThatFailedIsTriedAgainFromTheFileAsItWas() throws {
        let s = try storyWithOldLooks()
        let file = try Data(contentsOf: url(s, LookFile.story)), write = store.looksAside.write
        let guide = store.visualGuide(for: s)
        store.looksAside.write = { _, _ in throw DMError(message: "full") }
        store.saveVisualGuide(guide, for: s)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url(s, LookFile.beforeMoves).path))
        XCTAssertNotEqual(try Data(contentsOf: url(s, LookFile.story)), file)
        store.looksAside.write = write
        store.saveVisualGuide(guide, for: s)
        XCTAssertEqual(try Data(contentsOf: url(s, LookFile.beforeMoves)), file)
    }

    func testAStoryIsLookedAtOncePerRun() throws {
        let s = store.createStory(title: "Run", bible: "")
        store.saveVisualGuide(old().settled(), for: s)
        XCTAssertEqual(store.looksAside.done.count, 1)
        XCTAssertTrue(store.looksAside.waiting.isEmpty)
        store.store(old(), url(s, LookFile.story))
        store.saveVisualGuide(old().settled(), for: s)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url(s, LookFile.beforeMoves).path), "not looked at again")
    }

    func testNoCopyWithoutARepair() throws {
        let s = store.createStory(title: "Run", bible: "")
        store.saveVisualGuide(old().settled(), for: s)
        store.saveVisualGuide(old().settled(), for: s)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url(s, LookFile.beforeMoves).path))
    }

    /// What makeMissingSheets asks of a people before it queues a line-up.
    func testNoPictureIsPaintedAgainByItself() throws {
        let s = try storyWithOldLooks()
        let e = try XCTUnwrap(store.visualGuide(for: s).entry("sillari"))
        XCTAssertNotNil(PlateRules.usable(.lineup, of: e))
        XCTAssertTrue(PictureMarks.guards("lineup.jpg", of: e))
    }

    func testAUniversesOldLooksShowNoUpdate() throws {
        var m = UniverseManifest(title: "Hollow Fen")
        m.version = 1
        let world = World(entries: [WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true)])
        var guide = old()
        guide.entries[0].plates = nil
        guide.entries[0].approved = nil
        let data = try UniverseLibrary.pack(m, world: world, guide: guide, art: [:])
        let u = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
        let s = store.createStory(title: "Run", bible: "", universe: u)
        XCTAssertEqual(store.visualGuide(for: s).entry("sillari")?.look, "Tall people")

        // A story planted by an older build kept the old words in its base and its own file.
        let base = try XCTUnwrap(store.baseCanon(for: s))
        store.saveBase(CanonRules.Canon(world: base.world, looks: guide), for: s)
        store.store(guide, url(s, LookFile.story))
        let mine = CanonRules.Canon(world: store.world(for: s), looks: store.visualGuide(for: s))
        let theirs = try XCTUnwrap(store.universeCanon(u, era: nil))
        let plan = CanonRules.plan(base: store.baseCanon(for: s), mine: mine, theirs: theirs, shownWorld: [], shownLooks: [])
        XCTAssertFalse((plan.added + plan.changed + plan.conflicts + plan.removed).contains { $0.key == "sillari" })
    }

    func testASceneStillSaysWhatWasShared() {
        func look(_ m: VisualEntry, ownSheet: Bool = false, at: StoryMoment? = nil) -> String {
            let g = VisualGuide(entries: [old().entries[0], m]).settled()
            return g.pictureLook(g.entries[1], at: at, ownSheet: ownSheet)
        }
        XCTAssertEqual(look(member("Green eyes")), "One of the Sillari: Tall people. Green eyes. Silver hair.")
        XCTAssertFalse(look(member("Green eyes")).lowercased().contains("olive"), "a must-show item was never in a scene's words")
        XCTAssertFalse(look(member("Green eyes"), ownSheet: true).lowercased().contains("silver"), "mustShowLine says it there")
        XCTAssertFalse(look(member("Green eyes", more: [LookTrait(key: "hair", text: "black hair")])).lowercased().contains("silver"))

        var dyed = member("Green eyes")
        dyed.layers = [LookLayer(id: "l1", label: "Dyed", start: StoryMoment(chapter: 2), paint: .swap, sets: ["hair": "black hair"])]
        XCTAssertTrue(look(dyed, at: StoryMoment(chapter: 1)).contains("Silver hair"))
        XCTAssertFalse(look(dyed, at: StoryMoment(chapter: 3)).lowercased().contains("silver"))
    }

    func testRepairingAtEveryReadIsQuick() {
        let guide = VisualGuide(entries: Array(repeating: old().entries[0], count: 20))
        let start = Date()
        for _ in 0..<10 { _ = guide.settled() }
        let each = Date().timeIntervalSince(start) / 10
        print("settled() of 20 peoples: \(each * 1000) ms")
        XCTAssertLessThan(each, 0.5)
    }
}
