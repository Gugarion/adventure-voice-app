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
        XCTAssertEqual(store.load(LibraryInfo.self, store.seedInfoURL(u))?.manifest.version, 3)
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertEqual(try install(4).id, u.id)
        XCTAssertEqual(store.seedNumber(u), 4, "an update brings its own number")
    }

    /// Older builds kept the file's details in library.json, beside the seed.
    private func asAnOlderBuildLeft(_ u: UniverseMeta) throws {
        let info = try XCTUnwrap(store.received(u))
        store.store(info, store.libraryURL(u))
        for url in [store.seedInfoURL(u), store.seedNotesURL(u), store.beganNotesURL(u), store.seedPronunciationsURL(u)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func testASeedFromAnOlderBuildUsesTheLibrarysNumber() throws {
        let u = try install(3)
        try asAnOlderBuildLeft(u)
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertEqual(store.version(ofFile: id), 3)
        XCTAssertEqual(try install(4).id, u.id, "still the same universe")
        XCTAssertEqual(store.seedNumber(u), 4)
        XCTAssertEqual(store.load(LibraryInfo.self, store.libraryURL(u))?.manifest.version, 4, "an older build on another phone reads this one")
    }

    /// Without its own details the seed's number is read from library.json, which a share changes: they move first.
    func testAShareKeepsAnOlderSeedsNumber() throws {
        let u = try install(3)
        try asAnOlderBuildLeft(u)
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
            XCTAssertEqual(store.load(LibraryInfo.self, store.seedInfoURL(u))?.manifest.version, 3)
            XCTAssertFalse(store.universeUpdateWaiting(for: s))
        }
    }

    /// An older build shared it, so the seed has no details: the file the share was based on still tells the number.
    func testASeedSharedByAnOlderBuildTakesTheNumberOfTheFileBehindIt() throws {
        let u = try install(3)
        let s = store.createStory(title: "New run", bible: "", universe: u)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(shared.manifest, from: s)
        try FileManager.default.removeItem(at: store.seedInfoURL(u))
        XCTAssertEqual(store.seedNumber(u), 3)
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
        XCTAssertEqual(store.version(ofFile: id), 3)

        let again = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Hollow Fen, mine"))
        store.markExported(again.manifest, from: s)
        XCTAssertEqual(store.seedNumber(u), 3)
    }

    /// An older build took update 4 and knew nothing of the details in the seed, which still say 3.
    func testDetailsLeftBehindByAnOlderBuildArePutRight() throws {
        let u = try install(3)
        let s = store.createStory(title: "New run", bible: "", universe: u)
        let three = try XCTUnwrap(store.received(u))
        _ = try install(4)
        store.store(try XCTUnwrap(store.received(u)), store.libraryURL(u))
        store.store(three, store.seedInfoURL(u))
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
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.seedInfoURL(u).path))
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
    }

    // MARK: An update replaces the seed and nothing else

    private static let began = "## Places\nAn old mill.\n\n## People\nOrla mends nets.\n\n## Universe Vault\nSECRETWORD one.\n"
    private static let newer = "## Places\nA new mill.\n\n## People\nOrla mends sails.\n\n## Weather\nFog.\n\n## Universe Vault\nSECRETWORD two.\n"

    private func file(_ version: Int, notes: String, orla: String = "red coat", ceiling: UniverseManifest.ContentCeiling? = nil,
                      says sounds: String? = nil) throws -> UniverseLibrary.Opened {
        var m = UniverseManifest(title: "Hollow Fen")
        m.id = id
        m.version = version
        m.ceiling = ceiling
        let guide = VisualGuide(style: "Ink and wash", entries: [
            VisualEntry(key: "orla", kind: "character", name: "Orla", look: orla, referenceImage: "orla-\(version).png", sheet: true)])
        let world = World(entries: [WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true)])
        var o = try UniverseLibrary.open(UniverseLibrary.pack(m, world: world, guide: guide, bible: notes,
                                                              art: ["orla-\(version).png": Data([137, 80, 78, 71, UInt8(version)])]))
        if let sounds {
            o.files[UniversePackage.pronunciationsPath] = try JSONEncoder().encode([Pronunciation(term: "Orla", sounds: sounds)])
        }
        return o
    }

    /// Everything under a folder, by path.
    private func contents(_ dir: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for path in (try? FileManager.default.subpathsOfDirectory(atPath: dir.path)) ?? [] {
            if let data = FileManager.default.contents(atPath: dir.appendingPathComponent(path).path) { out[path] = data }
        }
        return out
    }

    /// Runs `change`, keeping a copy of everything on disk after each of its steps. Then opens each copy, as the app
    /// would after being stopped there.
    private func stoppedAtEachStep(_ change: (() -> Void) throws -> Void, check: (StoryStore) throws -> Void) throws {
        let fm = FileManager.default
        let copies = fm.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString)")
        try fm.createDirectory(at: copies, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: copies) }
        var count = 0
        var failed: Error?
        let folder = self.folder!
        try change {
            do { try fm.copyItem(at: folder, to: copies.appendingPathComponent("\(count)")) } catch { failed = error }
            count += 1
        }
        if let failed { throw failed }
        XCTAssertGreaterThan(count, 3)
        for i in 0..<count { try check(StoryStore(root: copies.appendingPathComponent("\(i)/Stories"))) }
    }

    func testAFirstInstallStoppedAnywhereLeavesAllOrNothing() throws {
        let o = try file(1, notes: Self.began)
        let store = self.store!
        try stoppedAtEachStep({ step in _ = try UniverseLibrary.install(o, store: store, step: step) }) { copy in
            guard let u = copy.universes().first else { return }
            XCTAssertEqual(copy.seedNumber(u), 1)
            XCTAssertEqual(copy.universeBible(u), Self.began)
            XCTAssertEqual(copy.universeCanon(u, era: nil)?.looks.entry("orla")?.look, "Red coat.")
        }
        XCTAssertEqual(store.universes().count, 1)
    }

    func testAnUpdateStoppedAnywhereLeavesTheOldOrTheNew() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began, says: "OR-la"), store: store).universe
        let o = try file(2, notes: Self.newer, orla: "blue coat", says: "or-LAH")
        let store = self.store!
        var numbers: Set<Int> = []
        try stoppedAtEachStep({ step in _ = try UniverseLibrary.install(o, store: store, step: step) }) { copy in
            XCTAssertEqual(copy.universes().map(\.id), [u.id])
            let number = try XCTUnwrap(copy.seedNumber(u))
            numbers.insert(number)
            let new = number == 2
            XCTAssertEqual(copy.universeCanon(u, era: nil)?.looks.entry("orla")?.look, new ? "Blue coat." : "Red coat.")
            XCTAssertEqual(copy.seedNotes(u), new ? Self.newer : Self.began)
            XCTAssertEqual(copy.universeBible(u), Self.began, "the universe's own notes stay")
            XCTAssertEqual(copy.loadList(Pronunciation.self, copy.seedPronunciationsURL(u))?.map(\.sounds), [new ? "or-LAH" : "OR-la"])
            let left = try FileManager.default.contentsOfDirectory(atPath: copy.dir(u).path)
            XCTAssertFalse(left.contains { $0.hasPrefix(".seed") }, "nothing half done stays behind")
        }
        XCTAssertEqual(numbers, [1, 2])
    }

    func testAnUpdateTouchesNothingButTheSeed() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began), store: store).universe
        var s = store.createStory(title: "New run", bible: "Kit walks.", universe: u)
        s.title = "My run"
        store.save(s)
        store.saveUniverseBible(Self.began.replacingOccurrences(of: "mends nets", with: "left town"), for: u)
        store.savePronunciations([Pronunciation(term: "Kit", sounds: "KIT", scope: .universe)], for: s)
        let before = contents(folder)
        _ = try UniverseLibrary.install(try file(2, notes: Self.newer, orla: "blue coat"), store: store)
        let after = contents(folder)
        let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        XCTAssertFalse(changed.isEmpty)
        for path in changed {
            XCTAssertTrue(path.contains("\(u.id.uuidString)/seed/") || path.hasSuffix("\(u.id.uuidString)/library.json"), path)
        }
    }

    /// An older build finds a universe by library.json only: without it, it would install the same one again.
    func testAnOlderBuildStillKnowsTheUniverse() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began, ceiling: .kidsOnly), store: store).universe
        XCTAssertEqual(store.load(LibraryInfo.self, store.libraryURL(u))?.manifest.version, 1)
        _ = try UniverseLibrary.install(try file(2, notes: Self.newer), store: store)
        let info = try XCTUnwrap(store.load(LibraryInfo.self, store.libraryURL(u)))
        XCTAssertEqual(info.manifest.id, id)
        XCTAssertEqual(info.manifest.version, 2)
        XCTAssertEqual(info.manifest.ceiling, .kidsOnly)
        XCTAssertFalse(info.own)
    }

    func testAUniverseMadeHereIsntReplacedByItsOwnShare() throws {
        let s = store.createStory(title: "Mine", bible: "", universe: store.createUniverse(name: "Made here"))
        store.saveWorld(World(entries: [WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley.", common: true)]), for: s)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Made here"))
        store.markExported(shared.manifest, from: s)
        let before = contents(folder)
        XCTAssertThrowsError(try UniverseLibrary.install(try UniverseLibrary.open(shared.data), store: store))
        XCTAssertEqual(contents(folder), before)
    }

    func testAnUpdatedStoryReadsTheNewNotesAndKeepsWhatPlayWrote() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began), store: store).universe
        let one = store.createStory(title: "One", bible: "", universe: u), two = store.createStory(title: "Two", bible: "", universe: u)
        store.saveUniverseBible(Self.began.replacingOccurrences(of: "mends nets", with: "left town"), for: u)
        _ = try UniverseLibrary.install(try file(2, notes: Self.newer), store: store)
        XCTAssertFalse(store.universeNotes(u, for: one).contains("Fog"), "a story takes an update only when it's asked to")
        XCTAssertTrue(store.notesAreNewer(u, for: one))

        store.saveBaseNotes(store.seedNotes(u), for: one)
        let read = store.universeNotes(u, for: one)
        for text in ["A new mill.", "Orla left town.", "Fog.", "SECRETWORD two."] { XCTAssertTrue(read.contains(text), text) }
        XCTAssertFalse(NotesSections.withoutVaults(read).contains("SECRETWORD"))
        XCTAssertFalse(store.notesAreNewer(u, for: one))
        XCTAssertTrue(store.universeNotes(u, for: two).contains("An old mill."))
    }

    func testAKidsOnlyLimitStays() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began, ceiling: .kidsOnly), store: store).universe
        _ = try UniverseLibrary.install(try file(2, notes: Self.newer), store: store)
        XCTAssertEqual(store.ceiling(of: u), .kidsOnly)
    }

    func testThePlayersOwnShareIsntAnUpdateOfItself() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began), store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Mine"))
        store.markExported(shared.manifest, from: s)
        let before = contents(folder)
        XCTAssertThrowsError(try UniverseLibrary.install(try UniverseLibrary.open(shared.data), store: store))
        XCTAssertEqual(contents(folder), before)
        XCTAssertEqual(try UniverseLibrary.install(try file(2, notes: Self.newer), store: store).universe.id, u.id, "its own file still updates it")
        XCTAssertEqual(store.libraryInfo(for: u)?.manifest.id, shared.manifest.id, "and the share stays the player's")
    }

    // MARK: A ready-made universe an older build put here

    func testAnOlderReadyMadeUniverseIsSortedOutOnce() throws {
        let o = try file(1, notes: Self.began, says: "OR-la")
        let u = try UniverseLibrary.install(o, store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)
        try asAnOlderBuildLeft(u)
        let own = Self.began.replacingOccurrences(of: "mends nets", with: "left town")
        store.saveUniverseBible(own, for: u)
        store.savePronunciations([Pronunciation(term: "Orla", sounds: "OR-la", scope: .universe),
                                  Pronunciation(term: "Kit", sounds: "KIT", scope: .universe)], for: s)

        UniverseLibrary.takeOver(try file(2, notes: Self.newer), store: store)
        XCTAssertNil(store.beganNotes(u), "another update can't tell what came with this one")

        UniverseLibrary.takeOver(o, store: store)
        XCTAssertEqual(store.beganNotes(u), Self.began)
        XCTAssertEqual(store.seedNotes(u), Self.began)
        XCTAssertEqual(store.universeBible(u), own)
        XCTAssertEqual(store.pronunciations(for: s).map(\.term), ["Kit"])
        XCTAssertEqual(store.seedPronunciations(for: s).map(\.term), ["Orla"])

        let before = contents(folder)
        UniverseLibrary.takeOver(o, store: store)
        XCTAssertEqual(contents(folder), before)
    }

    /// It began as update 1, so update 2's texts say nothing about what came with it.
    func testAnOlderUniverseUpdatedByThisBuildIsLeftAlone() throws {
        let u = try UniverseLibrary.install(try file(1, notes: Self.began, says: "OR-la"), store: store).universe
        try asAnOlderBuildLeft(u)
        let two = try file(2, notes: Self.newer, says: "or-LAH")
        _ = try UniverseLibrary.install(two, store: store)
        let before = contents(folder)
        UniverseLibrary.takeOver(two, store: store)
        XCTAssertEqual(contents(folder), before)
    }

    func testSortingOutStoppedAnywhereLosesNothing() throws {
        let o = try file(1, notes: Self.began, says: "OR-la")
        let u = try UniverseLibrary.install(o, store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)
        try asAnOlderBuildLeft(u)
        store.savePronunciations([Pronunciation(term: "Orla", sounds: "OR-la", scope: .universe),
                                  Pronunciation(term: "Kit", sounds: "KIT", scope: .universe)], for: s)
        let store = self.store!
        try stoppedAtEachStep({ step in UniverseLibrary.takeOver(o, store: store, step: step) }) { copy in
            UniverseLibrary.takeOver(o, store: copy)
            XCTAssertEqual(copy.pronunciations(for: s).map(\.term), ["Kit"])
            XCTAssertEqual(copy.seedPronunciations(for: s).map(\.term), ["Orla"])
            XCTAssertEqual(copy.beganNotes(u), Self.began)
        }
    }

    func testAPronunciationThePlayerTookOutOrChangedStaysSo() throws {
        let o = try file(1, notes: Self.began, says: "OR-la")
        let u = try UniverseLibrary.install(o, store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: u)
        try asAnOlderBuildLeft(u)
        store.savePronunciations([Pronunciation(term: "Orla", sounds: "or-LAY", scope: .universe)], for: s)
        UniverseLibrary.takeOver(o, store: store)
        XCTAssertEqual(store.pronunciations(for: s).map(\.sounds), ["or-LAY"])

        try asAnOlderBuildLeft(u)
        store.savePronunciations([], for: s)
        UniverseLibrary.takeOver(o, store: store)
        XCTAssertEqual(store.seedPronunciations(for: s), [])
    }

    func testThePlayersPronunciationsComeBeforeTheUniverses() {
        let ours = [Pronunciation(term: "Orla", sounds: "OR-la", scope: .universe), Pronunciation(term: "Fen", sounds: "FEN", scope: .universe)]
        let mine = Pronunciation(term: "orla", sounds: "or-LAY", scope: .universe)
        let everywhere = Pronunciation(term: "Fen", sounds: "FAIN", scope: .everywhere)
        XCTAssertEqual(Set(Pronunciation.effective([mine], ours: ours).map(\.sounds)), ["or-LAY", "FEN"])
        XCTAssertEqual(Pronunciation.effective([everywhere], ours: ours).filter { $0.term == "Fen" }.map(\.sounds), ["FEN"])
    }

    /// The story's own list goes back; what other stories share stays as it is now.
    func testAStepBackLeavesSharedPronunciationsAlone() {
        var kit = Pronunciation(term: "Kit", sounds: "KIT")
        let fen = Pronunciation(term: "Fen", sounds: "FEN", scope: .universe)
        let gone = Pronunciation(term: "Ash", sounds: "ASH", scope: .universe)
        let then = [kit, fen, gone]
        kit.scope = .everywhere
        var newFen = fen
        newFen.sounds = "FAIN"
        let back = Pronunciation.steppedBack(to: then, from: [kit, newFen, Pronunciation(term: "Mira", sounds: "MEE-ra")])
        XCTAssertEqual(back, [kit, newFen], "taken out for every story, it stays out")
    }

    func testAUniverseBeingReplacedStaysOffICloud() {
        XCTAssertTrue(CloudRules.syncs("Universes/x/seed/world.json"))
        XCTAssertFalse(CloudRules.syncs("Universes/x/.seed-old/world.json"))
        XCTAssertFalse(CloudRules.syncs("Universes/.new-x/universe.json"))
    }
}
