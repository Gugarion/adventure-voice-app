import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A starting point saved from a story in a universe made here (Engine/StartingPoint.swift). Every name is made up.
final class StartingPointTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!
    private var u: UniverseMeta!
    private let designed = "5B0C4C7E-0000-4000-8000-000000000001", recorded = "5B0C4C7E-0000-4000-8000-000000000002"

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("starting-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
        u = store.createUniverse(name: "Ashen Vale")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private var voices: UniverseLibrary.VoiceAccess {
        let designed = self.designed, recorded = self.recorded
        var a = UniverseLibrary.VoiceAccess()
        a.isRecorded = { $0 == recorded }
        a.designed = { $0 == designed ? (Data("{}".utf8), Data("clip".utf8)) : nil }
        a.clipBytes = { $0 == designed ? 4 : 0 }
        return a
    }

    private func options(_ s: StoryMeta) -> UniverseLibrary.ExportOptions {
        var o = UniverseLibrary.options(for: s, store: store)
        o.secrets = .sealed
        return o
    }

    private func look(_ key: String, _ kind: String, _ name: String, photo: String? = nil) -> VisualEntry {
        var v = VisualEntry(key: key, kind: kind, name: name, look: "as told", referenceImage: key + ".png", sheet: true)
        v.photo = photo
        return v.saved()
    }

    /// A story with a world: Mira is the player's, Fenn is drawn from a photo, Odo speaks in a recorded voice, and the
    /// Quiet Hand hasn't been found out.
    private func played(_ title: String = "The Lantern Road") -> StoryMeta {
        let s = store.createStory(title: title, bible: "## Player character\nMira, a thief.\n\n## DM Vault\nThe twist is Lark.", universe: u)
        store.saveWorld(World(entries: [
            WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley.", common: true),
            WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true),
            WorldEntry(id: "cult", kind: .faction, name: "The Quiet Hand", known: "Whispered of.", secret: "Runs the vale.", picture: "cult-card.png"),
        ]), for: s)
        store.saveVisualGuide(VisualGuide(style: "Ink and wash", entries: [
            look("grukk", "character", "Grukk"), look("odo", "character", "Odo"), look("mira", "character", "Mira"),
            look("fenn", "character", "Fenn", photo: "fenn-photo.jpg"), look("mill", "place", "Old Mill"), look("cult-den", "place", "The Quiet Hand"),
        ]), for: s)
        store.saveVoices(["grukk": VoiceProfile(engine: .custom, voice: designed), "odo": VoiceProfile(engine: .custom, voice: recorded)], for: s)
        for name in ["grukk", "odo", "mira", "fenn", "mill", "cult-den", "cult-card"] {
            try? Data([137, 80, 78, 71, UInt8(name.count)]).write(to: store.artDir(s).appendingPathComponent(name + ".png"))
        }
        try? Data([255, 216, 255]).write(to: store.artDir(s).appendingPathComponent("fenn-photo.jpg"))
        return s
    }

    private func save(_ s: StoryMeta, step: () -> Void = {}) throws {
        try store.saveStartingPoint(from: s, options: options(s), voices: voices, step: step)
    }

    /// Every file under a folder, by path.
    private func contents(_ dir: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for path in (try? FileManager.default.subpathsOfDirectory(atPath: dir.path)) ?? [] {
            if let data = FileManager.default.contents(atPath: dir.appendingPathComponent(path).path) { out[path] = data }
        }
        return out
    }

    private func changed(_ before: [String: Data], _ after: [String: Data]) -> [String] {
        Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }.sorted()
    }

    private func art(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    private func seedArt() -> [String] { art(store.seedDir(u).appendingPathComponent("art")) }

    // MARK: What it's for

    func testANewStoryBeginsWithTheWorldLooksVoicesAndPicturesOfTheStartingPoint() throws {
        let before = store.createStory(title: "Too early", bible: "", universe: u)
        XCTAssertTrue(store.visualGuide(for: before).entries.isEmpty)
        let s = played()
        let bare = store.createStory(title: "Still too early", bible: "", universe: u)
        XCTAssertTrue(store.visualGuide(for: bare).entries.isEmpty, "without a starting point nothing is copied from another story")

        try save(s)
        let new = store.createStory(title: "New run", bible: "", universe: u)
        XCTAssertEqual(Set(store.world(for: new).entries.map(\.id)), ["vale", "mill", "cult"])
        XCTAssertEqual(store.visualGuide(for: new).style, "Ink and wash")
        let keys = Set(store.visualGuide(for: new).entries.map(\.key))
        XCTAssertTrue(keys.isSuperset(of: ["grukk", "odo", "mill"]))
        XCTAssertTrue(keys.isDisjoint(with: ["mira", "fenn"]))
        XCTAssertEqual(store.voices(for: new)["grukk"]?.voice, designed)
        XCTAssertNil(store.voices(for: new)["odo"])
        XCTAssertTrue(store.hasPicture("grukk.png", in: new))
        XCTAssertTrue(store.hasPicture("mill.png", in: new))
        XCTAssertEqual(store.savedPlanting(for: new)?.universeVersion, store.seedNumber(u))
        XCTAssertNotNil(store.seedNumber(u))
    }

    func testOnlyTheSeedAndTheSourcesOwnRecordChange() throws {
        let s = played()
        _ = store.createStory(title: "Another", bible: "Kit walks.", universe: u)
        store.saveUniverseBible("## Places\nAn old mill.\n\n## Universe Vault\nSECRETWORD.\n", for: u)
        store.savePronunciations([Pronunciation(term: "Grukk", sounds: "GRUCK", scope: .universe)], for: s)
        let before = contents(folder)
        try save(s)
        let own: Set<String> = [store.plantingURL(s), store.baseWorldURL(s), store.baseLooksURL(s)].reduce(into: []) { $0.insert($1.lastPathComponent) }
        for path in changed(before, contents(folder)) {
            let ours = path.contains("\(u.id.uuidString)/seed/") || path.hasSuffix("\(u.id.uuidString)/library.json")
                || (path.contains(s.id.uuidString) && own.contains((path as NSString).lastPathComponent))
            XCTAssertTrue(ours, path)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.seedNotesURL(u).path), "the notes are the universe's own")
    }

    func testItHoldsWhatASharedFileWould() throws {
        let s = played()
        let shared = try UniverseLibrary.export(story: s, store: store, options: options(s), voices: voices)
        try save(s)
        let other = StoryStore(root: folder.appendingPathComponent("Other"))
        let there = try UniverseLibrary.install(try UniverseLibrary.open(shared.data), store: other).universe
        XCTAssertEqual(store.universeCanon(u, era: nil), other.universeCanon(there, era: nil))
        XCTAssertEqual(seedArt(), art(other.seedDir(there).appendingPathComponent("art")))
        XCTAssertEqual(art(store.seedDir(u).appendingPathComponent("voices")), art(other.seedDir(there).appendingPathComponent("voices")))
        XCTAssertFalse(art(store.seedDir(u).appendingPathComponent("voices")).isEmpty)
    }

    func testNothingHiddenOrPrivateIsInItsPictures() throws {
        try save(played())
        XCTAssertEqual(seedArt(), ["grukk.png", "mill.png", "odo.png"])
        let start = try XCTUnwrap(store.startingPoint(u)?.start)
        XCTAssertEqual([start.players, start.photos, start.recordedVoices], [1, 1, 1])
        XCTAssertEqual(start.title, "The Lantern Road")
    }

    // MARK: Replacing it

    func testASecondOneReplacesTheFirstWhole() throws {
        let s = played()
        try save(s)
        let first = try XCTUnwrap(store.seedNumber(u))
        let early = store.createStory(title: "Early", bible: "", universe: u)
        let own = store.createStory(title: "Elsewhere", bible: "", universe: u)
        try FileManager.default.removeItem(at: store.plantingURL(own))
        store.removeBase(for: own)

        store.saveVisualGuide(VisualGuide(style: "Ink and wash", entries: [look("grukk", "character", "Grukk")]), for: s)
        try save(s)
        XCTAssertEqual(store.seedNumber(u), first + 1)
        XCTAssertEqual(seedArt(), ["grukk.png"], "no picture of the old one stays")
        XCTAssertFalse(store.universeUpdateWaiting(for: s), "the story it came from has all of it")
        XCTAssertTrue(store.universeUpdateWaiting(for: early))
        XCTAssertFalse(store.universeUpdateWaiting(for: own), "a story with a world of its own isn't nagged")
        XCTAssertEqual(store.savedPlanting(for: early)?.universeVersion, first, "no story is changed by it")

        // A step back to before an update takes the number away (GameSession.steppedBack): it's offered again.
        var planting = try XCTUnwrap(store.savedPlanting(for: early))
        planting.universeVersion = nil
        store.savePlanting(planting, for: early)
        XCTAssertTrue(store.universeUpdateWaiting(for: early))
    }

    func testAShareInBetweenLeavesTheStartingPointAloneAndNeverSharesItsNumber() throws {
        let s = played()
        try save(s)
        let first = try XCTUnwrap(store.seedNumber(u))
        XCTAssertEqual(store.libraryInfo(for: u)?.unshared, true, "nothing was shared yet")
        let shared = try UniverseLibrary.export(story: s, store: store, options: options(s))
        store.markExported(shared.manifest, from: s)
        XCTAssertEqual(shared.manifest.version, first + 1)
        XCTAssertEqual(store.libraryInfo(for: u)?.unshared, nil)
        XCTAssertEqual(store.seedNumber(u), first)
        XCTAssertFalse(store.universeUpdateWaiting(for: s))
        XCTAssertTrue(store.isMadeHere(u))
        try save(s)
        XCTAssertEqual(store.seedNumber(u), first + 2)
        XCTAssertNil(store.libraryInfo(for: u)?.unshared, "it was shared before")
    }

    func testStoppedAnywhereItLeavesTheOldOrTheNew() throws {
        let s = played()
        try save(s)
        let first = try XCTUnwrap(store.seedNumber(u)), universe = u!
        store.saveVisualGuide(VisualGuide(style: "Oil paint", entries: [look("grukk", "character", "Grukk")]), for: s)
        let fm = FileManager.default, folder = self.folder!
        let copies = fm.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString)")
        try fm.createDirectory(at: copies, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: copies) }
        var count = 0
        var failed: Error?
        try save(s) {
            do { try fm.copyItem(at: folder, to: copies.appendingPathComponent("\(count)")) } catch { failed = error }
            count += 1
        }
        if let failed { throw failed }
        XCTAssertGreaterThan(count, 3)
        var numbers: Set<Int> = []
        for i in 0..<count {
            let copy = StoryStore(root: copies.appendingPathComponent("\(i)/Stories"))
            let number = try XCTUnwrap(copy.seedNumber(universe))
            numbers.insert(number)
            XCTAssertEqual(copy.universeCanon(universe, era: nil)?.looks.style, number == first ? "Ink and wash" : "Oil paint")
            XCTAssertGreaterThanOrEqual(copy.libraryInfo(for: universe)?.manifest.version ?? 0, number, "the next one gets a new number")
            XCTAssertTrue(copy.isMadeHere(universe))
        }
        XCTAssertEqual(numbers, [first, first + 1])
    }

    // MARK: Where it's refused

    func testAUniverseFromAFileKeepsItsMakersSeed() throws {
        let data = try StoryPlantingTests.universeFile(id: UUID(), version: 3, mill: "A mill.", orla: "red coat", picture: "orla-3.png")
        let theirs = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store).universe
        let s = store.createStory(title: "New run", bible: "", universe: theirs)
        XCTAssertFalse(store.isMadeHere(theirs))
        let before = contents(folder)
        XCTAssertThrowsError(try save(s))
        XCTAssertEqual(changed(before, contents(folder)), [])
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Mine now"))
        store.markExported(shared.manifest, from: s)
        XCTAssertFalse(store.isMadeHere(theirs), "sharing it on doesn't make it yours")
        XCTAssertNil(UniverseShelf.read(theirs, stories: [s], store: store).newStories)
    }

    func testAStoryWithNothingToTakeSaysSo() throws {
        let empty = store.createStory(title: "Empty", bible: "", universe: u)
        let older = played("Older")
        try Data("{}".utf8).write(to: store.loreURL(for: older))
        XCTAssertEqual(store.startingPointSources([empty, older]).map(\.state), [.nothing, .openFirst])
        XCTAssertThrowsError(try save(empty))
        XCTAssertThrowsError(try save(older))
        XCTAssertFalse(store.hasSeed(u))
        XCTAssertEqual(store.startingPointSources([played()]).map(\.state), [.ready])
    }

    // MARK: What the screens say

    func testThePreviewCountsWithoutChangingAFileAndNamesNothingHidden() throws {
        let s = played()
        let before = contents(folder)
        var p = try StartingPointPreview.read(s, store: store, options: options(s), voices: voices)
        XCTAssertEqual(changed(before, contents(folder)), [])
        XCTAssertEqual([p.pictures, p.voices, p.hidden], [3, 1, 1])
        XCTAssertGreaterThan(p.bytes, 4)
        XCTAssertNil(p.changes)
        XCTAssertEqual(Set(p.leftOut.map(\.reason)), [.photo, .player, .recordedVoice])

        try save(s)
        p = try StartingPointPreview.read(s, store: store, options: options(s), voices: voices)
        XCTAssertEqual(p.changes?.all, [], "nothing changed since")

        var world = store.world(for: s)
        world.entries.append(WorldEntry(id: "ford", kind: .place, name: "The Ford", known: "Cold.", common: true))
        world.entries.append(WorldEntry(id: "lark", kind: .person, name: "Lark Dovey", known: "Sells maps.", secret: "The twist."))
        world.entries.removeAll { $0.id == "mill" }
        store.saveWorld(world, for: s)
        let plan = try XCTUnwrap(try StartingPointPreview.read(s, store: store, options: options(s), voices: voices).changes)
        XCTAssertEqual(plan.added.compactMap(\.name), ["The Ford"])
        XCTAssertEqual(plan.removed.compactMap(\.name), ["Old Mill"])
        XCTAssertEqual(plan.hiddenCount, 1)
        XCTAssertFalse(plan.all.contains { $0.name == "Lark Dovey" || $0.name == "The Quiet Hand" })
    }

    /// Someone the table thinks alive has died: the list of what's gone mustn't tell.
    func testADeathTheTableHasntHeardOfDoesntShow() throws {
        let s = played()
        try save(s)
        var world = store.world(for: s)
        let i = try XCTUnwrap(world.entries.firstIndex { $0.id == "mill" })
        world.entries[i].status = .gone
        world.entries[i].seenStatus = .active
        store.saveWorld(world, for: s)
        let p = try StartingPointPreview.read(s, store: store, options: options(s), voices: voices)
        XCTAssertEqual(p.changes?.all, [])
        XCTAssertEqual(store.startingPointChoices(for: s).changedHidden, 0)
        try save(s)
        XCTAssertEqual(store.universeCanon(u, era: nil)?.world.entry("mill")?.status, .active)
        XCTAssertEqual(store.world(for: s).entry("mill")?.status, .gone, "the story keeps its own")
    }

    /// Something the old one showed and the new one hides is only counted.
    func testANameThatIsASecretNowIsntShown() {
        func canon(_ common: Bool) -> CanonRules.Canon {
            CanonRules.Canon(world: World(entries: [WorldEntry(id: "lark", kind: .person, name: "Lark Dovey", known: common ? "Sells maps." : "Gone.", common: common)]),
                             looks: VisualGuide(style: "ink", entries: [VisualEntry(key: "lark", kind: "character", name: "Lark Dovey", look: common ? "red" : "grey")]))
        }
        let plan = StartingPointPreview.changes(from: canon(true), to: canon(false))
        XCTAssertFalse(plan.all.isEmpty)
        XCTAssertTrue(plan.all.allSatisfy(\.hidden))
    }

    func testThePageSaysHowNewStoriesBegin() throws {
        XCTAssertNil(UniverseShelf.read(u, stories: [], store: store).newStories)
        let s = played()
        var new = UniverseShelf.read(u, stories: [s], store: store).newStories
        XCTAssertEqual(new, .init(canSave: true))
        try save(s)
        let page = UniverseShelf.read(u, stories: [s], store: store)
        new = page.newStories
        XCTAssertEqual(new?.title, "The Lantern Road")
        XCTAssertEqual(new?.start?.story, s.id)
        XCTAssertEqual(page.from, "Yours")
        XCTAssertEqual(page.hidden, 1)
        XCTAssertNil(page.takenFrom)
        new = UniverseShelf.read(u, stories: [], store: store).newStories
        XCTAssertNil(new?.title, "the story is gone or moved")
        XCTAssertEqual(new?.canSave, false)
    }

    func testTheWords() {
        XCTAssertEqual(StartingPointRules.from(title: "Tide", day: "12 March"), "New stories start from Tide as it was on 12 March.")
        XCTAssertEqual(StartingPointRules.from(title: nil, day: "12 March"), "New stories start from a starting point saved on 12 March.")
        var p = StartingPoint(story: StoryMeta(title: "Tide"), leftOut: [])
        XCTAssertNil(StartingPointRules.leftOut(p))
        (p.players, p.photos, p.recordedVoices) = (2, 1, 3)
        XCTAssertEqual(StartingPointRules.leftOut(p), "Left out: 2 players' characters, 1 look from a photo, 3 recorded voices.")
        XCTAssertNil(StartingPointRules.hidden(0))
        XCTAssertNil(StartingPointRules.sameNames(0))
    }

    // MARK: Bringing it into a story that grew apart

    /// Without a common start, the same place may have another id in each: it isn't added twice, and what comes in
    /// points at the story's own.
    func testAStoryWithItsOwnWorldGetsNothingTwice() {
        func canon(_ entries: [WorldEntry], _ looks: [VisualEntry]) -> CanonRules.Canon {
            CanonRules.Canon(world: World(entries: entries), looks: VisualGuide(style: "ink", entries: looks))
        }
        let mine = canon([WorldEntry(id: "mill-2", kind: .place, name: "The Old Mill", known: "Burnt.", common: true)],
                         [VisualEntry(key: "orla-b", kind: "character", name: "Orla", look: "green")])
        var ford = WorldEntry(id: "ford", kind: .place, name: "Ford", known: "Cold.", common: true)
        ford.links = [WorldLink(rel: WorldLink.Relation.allCases[0], to: "mill")]
        let theirs = canon([WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true), ford],
                           [VisualEntry(key: "orla", kind: "character", name: "Orla", look: "red")])
        let plan = CanonRules.plan(base: nil, mine: mine, theirs: theirs, shownWorld: ["mill", "mill-2", "ford"], shownLooks: ["orla", "orla-b"])
        XCTAssertEqual(plan.added.map(\.key), ["ford"])
        XCTAssertEqual(plan.sameNames.count, 2)
        let out = CanonRules.apply(plan, mine: mine, theirs: theirs)
        XCTAssertEqual(Set(out.world.entries.map(\.id)), ["mill-2", "ford"])
        XCTAssertEqual(out.world.entry("mill-2")?.known, "Burnt.")
        XCTAssertEqual(out.world.entry("ford")?.links.map(\.to), ["mill-2"])
        XCTAssertEqual(out.looks.entries.map(\.key), ["orla-b"])

        // The next update still knows: what's new or changed there points at the story's own, and nothing else differs.
        XCTAssertTrue(CanonRules.plan(base: theirs, mine: out, theirs: theirs, shownWorld: [], shownLooks: []).isEmpty)
        var next = theirs
        next.world.entries[1].known = "Colder."
        var weir = WorldEntry(id: "weir", kind: .place, name: "Weir", known: "Loud.", common: true)
        weir.links = ford.links
        next.world.entries.append(weir)
        var kit = VisualEntry(key: "kit", kind: "character", name: "Kit", look: "tall")
        kit.shares = [SharedUse(key: "orla")]
        next.looks.entries.append(kit)
        let later = CanonRules.plan(base: theirs, mine: out, theirs: next, shownWorld: [], shownLooks: [])
        XCTAssertEqual(later.changed.map(\.key), ["ford"])
        XCTAssertEqual(later.added.map(\.key), ["weir", "kit"])
        let then = CanonRules.apply(later, mine: out, theirs: next)
        XCTAssertEqual(then.world.entry("ford")?.known, "Colder.")
        XCTAssertEqual(then.world.entry("ford")?.links.map(\.to), ["mill-2"])
        XCTAssertEqual(then.world.entry("weir")?.links.map(\.to), ["mill-2"])
        XCTAssertEqual(then.looks.entry("kit")?.shares?.map(\.key), ["orla-b"])
    }

    /// A name alone isn't enough: another kind of thing, or two that could be meant, comes in as new.
    func testOnlyTheSameThingCountsAsTheSame() {
        func canon(_ entries: [WorldEntry]) -> CanonRules.Canon { CanonRules.Canon(world: World(entries: entries), looks: VisualGuide()) }
        func entry(_ id: String, _ kind: WorldEntry.Kind, _ name: String, _ aliases: [String] = []) -> WorldEntry {
            var e = WorldEntry(id: id, kind: kind, name: name, known: "Told.", common: true)
            e.aliases = aliases
            return e
        }
        func added(_ mine: [WorldEntry], _ theirs: [WorldEntry]) -> [String] {
            CanonRules.plan(base: nil, mine: canon(mine), theirs: canon(theirs), shownWorld: [], shownLooks: []).added.map(\.key)
        }
        XCTAssertEqual(added([entry("a", .person, "Raven")], [entry("b", .house, "Raven")]), ["b"])
        XCTAssertEqual(added([entry("a", .settlement, "Reed")], [entry("b", .place, "Reed")]), [])
        XCTAssertEqual(added([entry("a", .person, "Captain Moss", ["Moss"])], [entry("b", .person, "Moss")]), [])
        XCTAssertEqual(added([entry("a", .person, "Ada", ["Moss"]), entry("c", .person, "Bram", ["Moss"])], [entry("b", .person, "Moss")]), ["b"])
        XCTAssertEqual(added([entry("a", .person, "Moss")], [entry("b", .person, "Moss"), entry("c", .person, "Bram", ["Moss"])]), ["c"])
    }
}
