import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A universe's eras: how they add up, how they travel in a universe file, and how a story keeps to the one it
/// started in. The update itself runs through the session (SessionPortsTests). Every name here is made up.
final class UniverseErasTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eras-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: The fixture: "Hollow Fen", then a flood, then the rebuilding

    private static func orla(_ look: String, _ picture: String) -> VisualEntry {
        VisualEntry(key: "orla", kind: "character", name: "Orla", look: look, referenceImage: picture, sheet: true)
    }

    static let timeline = UniverseTimeline(eras: [
        // Written out of order on purpose: `order` decides.
        UniverseEra(id: "rebuilding", title: "The Rebuilding", order: 2, summary: "New walls go up.",
                    world: [WorldRules.Patch(id: "mill", known: "A new stone mill."),
                            WorldRules.Patch(id: "wall", kind: .place, name: "Fen Wall", known: "Half built.", common: true)],
                    looks: [orla("grey cloak", "orla-grey.png")]),
        UniverseEra(id: "flood", title: "The Flood", order: 1, summary: "The fen is under water.",
                    world: [WorldRules.Patch(id: "mill", known: "A drowned mill.", status: .gone),
                            WorldRules.Patch(id: "ford", retire: "Under water")],
                    looks: [orla("oilskin coat", "orla-oilskin.png")], removedLooks: ["bram"])])

    static func universeFile(id: UUID = UUID(), version: Int = 1, timeline: UniverseTimeline = timeline,
                             sealed: [UniverseEraSecrets] = [], keeper: String = "red hair") throws -> Data {
        var m = UniverseManifest(title: "Hollow Fen")
        m.id = id
        m.version = version
        m.secrets = .sealed
        let world = World(entries: [WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true),
                                    WorldEntry(id: "ford", kind: .place, name: "Ford", known: "Shallow.", common: true)])
        let guide = VisualGuide(style: "Ink and wash", entries: [
            orla("red coat", "orla-red.png"),
            VisualEntry(key: "bram", kind: "character", name: "Bram", look: "brown beard"),
            VisualEntry(key: "keeper", kind: "character", name: "The Keeper", look: keeper)])
        let art = Dictionary(uniqueKeysWithValues: ["orla-red.png", "orla-oilskin.png", "orla-grey.png"].map {
            ($0, Data([137, 80, 78, 71]) + Data($0.utf8)) })
        return try UniverseLibrary.pack(m, world: world, guide: guide, timeline: timeline, sealedEras: sealed, art: art)
    }

    private func install(_ data: Data) throws -> UniverseMeta {
        try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
    }

    // MARK: Resolving

    func testErasAddUpInOrder() throws {
        let u = try install(Self.universeFile())
        let bare = try XCTUnwrap(store.universeCanon(u, era: nil))
        XCTAssertEqual(bare.world.entry("mill")?.known, "A mill.")
        XCTAssertNotNil(bare.looks.entry("bram"))

        let flood = try XCTUnwrap(store.universeCanon(u, era: "flood"))
        XCTAssertEqual(flood.world.entry("mill")?.known, "A drowned mill.")
        XCTAssertEqual(flood.world.entry("ford")?.status, .retired)
        XCTAssertNil(flood.world.entry("wall"), "a later era's change")
        XCTAssertEqual(flood.looks.entry("orla")?.look, "Oilskin coat.")
        XCTAssertNil(flood.looks.entry("bram"))

        let rebuilding = try XCTUnwrap(store.universeCanon(u, era: "rebuilding"))
        XCTAssertEqual(rebuilding.world.entry("mill")?.known, "A new stone mill.")
        XCTAssertEqual(rebuilding.world.entry("mill")?.status, .gone, "what the era before changed stays changed")
        XCTAssertEqual(rebuilding.world.entry("ford")?.status, .retired)
        XCTAssertEqual(rebuilding.world.entry("wall")?.firstChapter, 1)
        XCTAssertEqual(rebuilding.looks.entry("orla")?.look, "Grey cloak.")
        XCTAssertNil(rebuilding.looks.entry("bram"))
        XCTAssertEqual(rebuilding.looks.style, "Ink and wash")

        XCTAssertNil(store.universeCanon(u, era: "nowhen"), "never the bare universe in place of a lost era")
    }

    func testAnEraMayChangeWhatPlayCannot() throws {
        var fixed = WorldEntry(id: "gate", kind: .place, name: "Fen Gate", known: "Open.")
        fixed.tier = .locked
        let crest = WorldEntry(id: "crest", kind: .design, name: "Heron crest", look: "a white heron")
        let canon = CanonRules.Canon(world: World(entries: [fixed, crest]), looks: VisualGuide())
        let patches = [WorldRules.Patch(id: "gate", known: "Walled up."), WorldRules.Patch(id: "crest", look: "a black heron")]
        let t = UniverseTimeline(eras: [UniverseEra(id: "later", title: "Later", order: 1, world: patches)])

        let r = try XCTUnwrap(CanonRules.resolve(canon, timeline: t, era: "later"))
        XCTAssertTrue(r.issues.isEmpty)
        XCTAssertEqual(r.canon.world.entry("gate")?.known, "Walled up.")
        XCTAssertEqual(r.canon.world.entry("gate")?.tier, .locked, "still fixed for the story")
        XCTAssertEqual(r.canon.world.entry("crest")?.look, "a black heron")

        // The DM's own changes still can't.
        XCTAssertEqual(WorldRules.apply(patches, to: canon.world, by: .dm, chapter: 2).issues.count, 2)
    }

    func testAChangeThatCannotBeMadeIsReported() throws {
        let t = UniverseTimeline(eras: [UniverseEra(id: "later", title: "Later", order: 1, world: [WorldRules.Patch(id: "ghost", known: "?")])])
        let r = try XCTUnwrap(CanonRules.resolve(CanonRules.Canon(world: World(), looks: VisualGuide()), timeline: t, era: "later"))
        XCTAssertEqual(r.issues.map(\.id), ["ghost"])
    }

    // MARK: The picker's choices

    func testThereIsNothingToPickWithFewerThanTwoEras() {
        XCTAssertTrue(UniverseTimeline().choices.isEmpty)
        XCTAssertNil(UniverseTimeline().starting(nil))
        let one = UniverseTimeline(eras: [UniverseEra(id: "flood", title: "The Flood", order: 1)])
        XCTAssertTrue(one.choices.isEmpty)
        XCTAssertEqual(one.starting(nil)?.id, "flood", "its only era is when stories take place")
        XCTAssertEqual(Self.timeline.choices.map(\.id), ["flood", "rebuilding"])
        XCTAssertEqual(Self.timeline.starting(nil)?.id, "flood")
        XCTAssertEqual(Self.timeline.starting("rebuilding")?.id, "rebuilding")
    }

    // MARK: In a universe file

    func testAFileWithoutErasHasNoTimeline() throws {
        let opened = try UniverseLibrary.open(Self.universeFile(timeline: UniverseTimeline()))
        XCTAssertEqual(opened.manifest.formatVersion, UniverseManifest.currentFormat)
        XCTAssertNil(opened.files[UniversePackage.timelinePath])
        let u = try UniverseLibrary.install(opened, store: store).universe
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.timelineURL(u).path))
        let s = store.createStory(title: "New run", bible: "", universe: u)
        XCTAssertNil(try XCTUnwrap(store.savedPlanting(for: s)).era)
        XCTAssertEqual(store.world(for: s).entry("mill")?.known, "A mill.")
    }

    func testErasTravelWithTheirSecretsSealed() throws {
        let secrets = [UniverseEraSecrets(era: "flood", world: [
            WorldRules.Patch(id: "mill", secret: "The miller opened the sluice."),
            WorldRules.Patch(id: "vault", kind: .place, name: "Sunken Vault", secret: "Under the mill.")])]
        let opened = try UniverseLibrary.open(Self.universeFile(sealed: secrets))
        XCTAssertEqual(opened.manifest.formatVersion, UniverseManifest.currentFormat)
        for (path, data) in opened.files {
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains("sluice") || text.contains("Sunken Vault"), "\(path) gives a secret away")
        }

        let u = try UniverseLibrary.install(opened, store: store).universe
        let t = store.timeline(for: u)
        XCTAssertEqual(t.ordered.map(\.id), ["flood", "rebuilding"])
        XCTAssertEqual(t.era("rebuilding"), Self.timeline.era("rebuilding"))
        XCTAssertEqual(t.era("flood")?.world, try XCTUnwrap(Self.timeline.era("flood")).world + secrets[0].world)
        let rebuilding = try XCTUnwrap(store.universeCanon(u, era: "rebuilding"))
        XCTAssertEqual(rebuilding.world.entry("mill")?.secret, "The miller opened the sluice.")
        XCTAssertEqual(rebuilding.world.entry("vault")?.revealed, false)
    }

    func testAUniverseWhoseErasWouldNotArriveIsNotPacked() {
        func packing(_ patch: WorldRules.Patch, sealed: [UniverseEraSecrets] = []) throws {
            _ = try Self.universeFile(timeline: UniverseTimeline(eras: [UniverseEra(id: "flood", title: "The Flood", order: 1, world: [patch])]),
                                      sealed: sealed)
        }
        let fine = WorldRules.Patch(id: "mill", known: "Wet.")
        XCTAssertNoThrow(try packing(fine))
        XCTAssertThrowsError(try packing(WorldRules.Patch(id: "mil", known: "Wet.")), "a typo in an id")
        XCTAssertThrowsError(try packing(WorldRules.Patch(id: "mill", addLinks: [WorldLink(rel: .locatedIn, to: "nowhere")])))
        XCTAssertThrowsError(try packing(WorldRules.Patch(id: "mill", secret: "Haunted.")), "a secret in the open part")
        XCTAssertThrowsError(try packing(fine, sealed: [UniverseEraSecrets(era: "nowhen", world: [])]))
        XCTAssertThrowsError(try packing(fine, sealed: [UniverseEraSecrets(era: "flood", world: Array(repeating: fine, count: UniverseEras.maxChanges))]))
    }

    func testTheLimitsAreForTheWholeTimeline() {
        let p = WorldRules.Patch(id: "mill", knownBy: (0..<90).map { WorldEntry.Knowing(character: "c\($0)", version: String(repeating: "x", count: 9_000)) },
                                 addLinks: (0..<90).map { WorldLink(rel: .locatedIn, to: "p\($0)") })
        let many = Array(repeating: p, count: UniverseEras.maxChanges - 1)
        let t = UniverseTimeline(eras: [UniverseEra(id: "a", title: "A", order: 1, world: many), UniverseEra(id: "b", title: "B", order: 2, world: many)])
        XCTAssertFalse(UniverseEras.fits(t))
        let c = UniverseEras.cleaned(t, look: { $0 })
        XCTAssertTrue(UniverseEras.fits(c))
        XCTAssertEqual(c.eras.map(\.world.count), [UniverseEras.maxChanges - 1, 1])
        XCTAssertEqual(c.eras[1].world[0].knownBy?.count, 50)
        XCTAssertLessThan(c.eras[1].world[0].knownBy?[0].version?.count ?? .max, 4_100)
        XCTAssertEqual(c.eras[1].world[0].addLinks?.count, 20)
    }

    func testSecretsOfAnEraThatIsNotThereAreDropped() {
        let t = UniverseEras.joined(Self.timeline, secrets: [UniverseEraSecrets(era: "nowhen", world: [WorldRules.Patch(id: "x", kind: .item, name: "Lost")])])
        XCTAssertEqual(t, Self.timeline)
    }

    func testAnEraMayLeaveOutWhatItDoesNotChange() throws {
        let json = #"{"version":1,"eras":[{"id":"calm","title":"The Calm","order":3}]}"#
        let t = try JSONDecoder().decode(UniverseTimeline.self, from: Data(json.utf8))
        XCTAssertEqual(t.eras, [UniverseEra(id: "calm", title: "The Calm", order: 3)])
    }

    func testSomeoneElsesTimelineIsCleaned() throws {
        var stray = Self.orla("a coat", "../../world.json")
        stray.photo = "me.png"
        let long = String(repeating: "x", count: 9_000)
        let t = UniverseTimeline(eras: [
            UniverseEra(id: "flood", title: " The Flood ", order: 1, summary: long, world: [WorldRules.Patch(id: "mill", known: long)], looks: [stray]),
            UniverseEra(id: "flood", title: "Again", order: 2),
            UniverseEra(id: "blank", title: "  ", order: 3)])
        let u = try install(Self.universeFile(timeline: t))
        let eras = store.timeline(for: u).eras
        XCTAssertEqual(eras.map(\.title), ["The Flood"])
        XCTAssertLessThan(eras[0].summary.count, 1_100)
        XCTAssertLessThan(eras[0].world[0].known?.count ?? .max, 4_100)
        XCTAssertNil(eras[0].looks[0].referenceImage)
        XCTAssertNil(eras[0].looks[0].photo)
    }

    func testAFileWhoseTimelineCannotBeReadIsNotAdded() throws {
        var opened = try UniverseLibrary.open(Self.universeFile())
        opened.files[UniversePackage.timelinePath] = Data("not a timeline".utf8)
        XCTAssertThrowsError(try UniverseLibrary.install(opened, store: store))
        XCTAssertTrue(store.universes().isEmpty)

        var sealed = try UniverseLibrary.open(Self.universeFile(sealed: [
            UniverseEraSecrets(era: "flood", world: [WorldRules.Patch(id: "mill", secret: "The miller opened the sluice.")])]))
        sealed.files[UniversePackage.sealedPath] = Data("not sealed".utf8)
        XCTAssertThrowsError(try UniverseLibrary.install(sealed, store: store), "never without its secrets")
        XCTAssertTrue(store.universes().isEmpty)
    }

    // MARK: Stories

    func testAStoryStartsInItsEraWithOnlyThatErasPictures() throws {
        let u = try install(Self.universeFile())
        let s = store.createStory(title: "New run", bible: "", universe: u, era: "rebuilding")
        let p = try XCTUnwrap(store.savedPlanting(for: s))
        XCTAssertEqual(p.era, "rebuilding")
        XCTAssertEqual(p.plantedArt, ["orla-grey.png"])
        XCTAssertEqual(store.world(for: s).entry("mill")?.known, "A new stone mill.")
        XCTAssertEqual(store.visualGuide(for: s).entry("orla")?.look, "Grey cloak.")
        XCTAssertEqual(store.baseCanon(for: s)?.world, store.world(for: s))

        let first = store.createStory(title: "Another run", bible: "", universe: u)
        XCTAssertEqual(store.savedPlanting(for: first)?.era, "flood", "the earliest when none was picked")

        let told = try XCTUnwrap(store.universeContext(for: s))
        XCTAssertTrue(told.contains("**The Rebuilding.** New walls go up."))
        XCTAssertTrue(told.contains("Another run (The Flood, earlier than this story, chapter"))
        XCTAssertTrue(try XCTUnwrap(store.universeContext(for: first)).contains("New run (The Rebuilding, later than this story, chapter"))
    }

    func testAStoryFromBeforeTheErasStandsBeforeTheFirst() throws {
        let id = UUID()
        let u = try install(Self.universeFile(id: id, timeline: UniverseTimeline()))
        let old = store.createStory(title: "Old run", bible: "", universe: u)
        var moved = store.createStory(title: "Moved run", bible: "")
        XCTAssertFalse(try XCTUnwrap(store.universeContext(for: old)).contains("When this story takes place"))

        _ = try install(Self.universeFile(id: id, version: 2))
        moved.universeID = u.id
        store.save(moved)
        for s in [old, moved] {
            XCTAssertTrue(try XCTUnwrap(store.universeContext(for: s)).contains("**Before The Flood.**"))
            XCTAssertNil(try XCTUnwrap(store.planting(for: s)).era)
            XCTAssertFalse(store.universeEraGone(for: try XCTUnwrap(store.planting(for: s)), in: u))
        }
    }

    func testAStoryWhoseEraIsGoneKeepsWhatItHas() throws {
        let id = UUID()
        let u = try install(Self.universeFile(id: id))
        let s = store.createStory(title: "New run", bible: "", universe: u, era: "rebuilding")

        // Version 2 still has the era: an update waits. Version 3 has no eras at all.
        _ = try install(Self.universeFile(id: id, version: 2))
        XCTAssertTrue(store.universeUpdateWaiting(for: s))
        _ = try install(Self.universeFile(id: id, version: 3, timeline: UniverseTimeline()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.timelineURL(u).path), "nothing left of the old timeline")
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
        XCTAssertTrue(store.universeEraGone(for: try XCTUnwrap(store.planting(for: s)), in: u))
        XCTAssertEqual(store.world(for: s).entry("mill")?.known, "A new stone mill.")
        XCTAssertTrue(try XCTUnwrap(store.universeContext(for: s)).contains("**The Rebuilding.** New walls go up."), "the DM still knows when it is")
    }

    func testSharingAStoryFromAnEraMakesItsChangesOnlyOnce() throws {
        let u = try install(Self.universeFile())
        let s = store.createStory(title: "New run", bible: "", universe: u, era: "rebuilding")
        var o = UniverseLibrary.ExportOptions(title: "Hollow Fen, rebuilt")
        o.secrets = .sealed
        let opened = try UniverseLibrary.open(UniverseLibrary.export(story: s, store: store, options: o).data)
        XCTAssertNil(opened.files[UniversePackage.timelinePath])
        XCTAssertEqual(opened.manifest.formatVersion, UniverseManifest.currentFormat)
        XCTAssertNotEqual(opened.manifest.id, store.libraryInfo(for: u)?.manifest.id, "never a newer version of the one with eras")

        let again = store.createStory(title: "Their run", bible: "", universe: try UniverseLibrary.install(opened, store: store).universe)
        let world = store.world(for: again)
        XCTAssertEqual(world.entries.map(\.id), ["mill", "wall"], "the era's changes are part of the world; what it retired is gone")
        XCTAssertEqual(world.entry("mill")?.known, "A new stone mill.")
        XCTAssertEqual(world.entry("mill")?.status, .gone)
        XCTAssertEqual(store.visualGuide(for: again).entry("orla")?.look, "Grey cloak.")
        XCTAssertNil(store.visualGuide(for: again).entry("bram"))
    }
}
