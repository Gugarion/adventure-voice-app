import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Shared universes: the file container, what goes into a universe and what never does, sealed secrets,
/// opening someone else's file safely, installing, updating, and new stories starting from the shared setting.
/// Every name here is made up.
final class UniverseLibraryTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        // Stories in <folder>/Stories, so this test's universes land in <folder>/Universes and nowhere shared.
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("universe-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: ZIP

    func testZipRoundTripsAndChecksEveryEntry() throws {
        let files = ["manifest.json": Data("{}".utf8), "art/a.png": Data([1, 2, 3, 250]), "universe/bible.md": Data("Hello".utf8)]
        let zip = ZipStore.write(files)
        XCTAssertEqual(try ZipStore.read(zip), files)

        var broken = [UInt8](zip)
        broken[40] ^= 0xFF                 // inside the first entry's data
        XCTAssertThrowsError(try ZipStore.read(Data(broken)))
        XCTAssertThrowsError(try ZipStore.read(Data("not a zip at all, just words".utf8)))
    }

    func testZipRefusesPathsOutsideThePackageAndOversizedFiles() {
        XCTAssertNil(ZipStore.safePath("../escape.png"))
        XCTAssertNil(ZipStore.safePath("/etc/passwd"))
        XCTAssertNil(ZipStore.safePath("art/../../x"))
        XCTAssertNil(ZipStore.safePath("art\\x.png"))
        XCTAssertNil(ZipStore.safePath(".hidden"))
        XCTAssertEqual(ZipStore.safePath("art/sheet-1.png"), "art/sheet-1.png")

        let zip = ZipStore.write(["../escape.png": Data([1])])
        XCTAssertThrowsError(try ZipStore.read(zip)) { XCTAssertEqual($0 as? ZipStore.Problem, .badPath("../escape.png")) }
        var small = ZipStore.Limits.standard
        small.maxFileBytes = 2
        XCTAssertThrowsError(try ZipStore.read(ZipStore.write(["a.png": Data([1, 2, 3])]), limits: small))
    }

    // MARK: What goes in

    private func world() -> World {
        World(entries: [
            WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley.", common: true),
            WorldEntry(id: "house-orrin", kind: .house, name: "House Orrin", known: "Lords of the vale.", secret: "Secretly bankrupt.",
                       common: true, links: [WorldLink(rel: .flies, to: "orrin-sigil"), WorldLink(rel: .swornTo, to: "cult")]),
            WorldEntry(id: "orrin-sigil", kind: .design, name: "Orrin heron", known: "A grey heron.", common: true),
            WorldEntry(id: "cult", kind: .faction, name: "The Quiet Hand", known: "", secret: "Runs the vale from below."),
            WorldEntry(id: "old-lord", kind: .ruler, name: "Lord Bram", known: "The old lord.", common: true, status: .dead),
            WorldEntry(id: "siege", kind: .event, name: "The siege", known: "It happened in chapter 2.", revealed: true),
            WorldEntry(id: "rumour", kind: .place, name: "Sunken tower", known: "A player says it exists.", revealed: true, tier: .claim),
        ])
    }

    func testSettingOnlyKeepsWhatPlayersMayKnowAndNoSecrets() {
        let split = UniverseRules.split(world(), mode: .settingOnly)
        let ids = split.world.entries.map(\.id)
        XCTAssertEqual(Set(ids), ["vale", "house-orrin", "orrin-sigil"])
        XCTAssertTrue(split.sealed.isEmpty)
        XCTAssertNil(split.world.entry("house-orrin")?.secret)
        // A link to something left out is dropped, so nothing dangles.
        XCTAssertEqual(split.world.entry("house-orrin")?.links.map(\.to), ["orrin-sigil"])
        XCTAssertEqual(split.leftOutChanged, ["old-lord"])
    }

    func testOnlyWhatPlayChangedIsAskedAboutAndHiddenNamesStayHidden() {
        var base = world()
        // Dead from the start: part of the world, so it goes along without asking.
        XCTAssertEqual(UniverseRules.changedInPlay(world(), base: base).named, [])
        let split = UniverseRules.split(world(), base: base, mode: .settingOnly)
        XCTAssertEqual(split.world.entry("old-lord")?.status, .dead)
        XCTAssertTrue(split.leftOutChanged.isEmpty)

        // Died in play, and a faction nobody has discovered fell.
        base.entries[4].status = .active
        var now = world()
        now.entries[3].status = .gone
        let changed = UniverseRules.changedInPlay(now, base: base)
        XCTAssertEqual(changed.named.map(\.id), ["old-lord"])
        XCTAssertEqual(changed.hidden, 1)
        XCTAssertEqual(Set(UniverseRules.split(now, base: base, mode: .sealed).leftOutChanged), ["old-lord", "cult"])
    }

    func testSealedCarriesSecretsAndHiddenEntriesForTheDM() {
        let split = UniverseRules.split(world(), mode: .sealed, changed: ["old-lord": .backToActive])
        XCTAssertEqual(Set(split.sealed.map(\.id)), ["house-orrin", "cult"])
        XCTAssertNil(split.world.entry("cult"))                       // never in the open part
        XCTAssertEqual(split.world.entry("old-lord")?.status, .active)
        let joined = UniverseRules.joined(split.world, sealed: split.sealed)
        XCTAssertEqual(joined.entry("house-orrin")?.secret, "Secretly bankrupt.")
        XCTAssertNotNil(joined.entry("cult"))
    }

    func testSealingHidesTextButIsReversible() {
        let id = UUID()
        let plain = Data("The heron lord is a fraud.".utf8)
        let sealed = UniversePackage.seal(plain, id: id)
        XCTAssertFalse(String(decoding: sealed, as: UTF8.self).contains("heron"))
        XCTAssertEqual(UniversePackage.unseal(sealed, id: id), plain)
    }

    func testFanSourcesIgnoreOriginalAndOpenRules() {
        XCTAssertEqual(UniverseRules.fanSources(["Original", "5e SRD 5.2.1", nil, "", "Some Famous Saga", "some famous saga"]),
                       ["Some Famous Saga"])
    }

    private func guide() -> VisualGuide {
        var orc = VisualEntry(key: "grukk", kind: "character", name: "Grukk", look: "green-skinned, tusked")
        orc.referenceImage = "grukk-sheet.png"
        orc.layers = [LookLayer(id: "scar", label: "Scar", start: StoryMoment(chapter: 3), lasts: .permanent),
                      LookLayer(id: "crown", label: "Old crown", start: StoryMoment(chapter: 1), lasts: .permanent, world: true)]
        var hero = VisualEntry(key: "mira", kind: "character", name: "Mira", look: "red hair")
        hero.referenceImage = "mira-sheet.png"
        var photo = VisualEntry(key: "tam", kind: "character", name: "Tam", look: "short")
        photo.photo = "tam-photo.jpg"
        photo.referenceImage = "tam-sheet.png"
        var heron = VisualEntry(key: "heron", kind: SharedDesignRules.kind, name: "Orrin heron", look: "a grey heron")
        heron.referenceImage = "heron-card.png"
        return VisualGuide(style: "painterly", entries: [orc, hero, photo, heron])
    }

    func testLooksLeaveOutPlayersPhotosAndChangesBegunInPlay() {
        let r = UniverseLibrary.exportGuide(guide(), players: ["mira"], readyMade: [], pictures: [.characters])
        XCTAssertEqual(r.guide.entries.map(\.key), ["grukk", "heron"])
        XCTAssertEqual(Set(r.leftOut.map(\.reason)), [.player, .photo])
        XCTAssertEqual(r.guide.entry("grukk")?.layers?.map(\.id), ["crown"])
        XCTAssertEqual(r.files, ["grukk-sheet.png"])              // designs' pictures switched off
        XCTAssertNil(r.guide.entry("heron")?.referenceImage)

        let ready = UniverseLibrary.exportGuide(guide(), players: ["mira"], readyMade: ["mira"], pictures: Set(UniverseManifest.PictureGroup.allCases))
        XCTAssertNotNil(ready.guide.entry("mira"))
        XCTAssertNil(ready.guide.entry("tam"))                     // a photo is never exported, ready-made or not
    }

    func testPlayerSectionOfTheBible() {
        let bible = "# Story\n\n## Premise\nA vale.\n\n## Player character\nMira, a red-haired thief.\n\n## Cast\nGrukk."
        XCTAssertEqual(UniverseLibrary.playerSection(bible).trimmingCharacters(in: .whitespacesAndNewlines), "Mira, a red-haired thief.")
        // Missing a player's character would send them out with the universe, so every layout counts.
        for notes in ["## Characters\n### Player character\nMira.\n### Others\nGrukk.\n", "# Story bible\n## 2. Player character\nMira.\n## Cast\nGrukk.\n",
                      "## Premise\nA vale.\n2. Player character\nMira.\n3. Cast\nGrukk.\n", "**Player character:** Mira.\n**Cast:** Grukk.\n",
                      "## Player character\r\nMira.\r\n## Cast\r\nGrukk.\r\n"] {
            let found = UniverseLibrary.playerSection(notes)
            XCTAssertTrue(found.contains("Mira"), notes)
            XCTAssertFalse(found.contains("Grukk"), notes)
        }
        let two = UniverseLibrary.playerSection("## Player characters\n### Player character: Mira\nA thief.\n### Lark\nA lamplighter.\n## Cast\nGrukk.\n")
        XCTAssertTrue(two.contains("Mira") && two.contains("Lark") && !two.contains("Grukk"), two)
        XCTAssertTrue(UniverseLibrary.playerSection("## Player character: Mira\nA thief.\n").contains("Mira"))
        XCTAssertTrue(UniverseLibrary.playerSection("## Player  character\nMira.\n").contains("Mira"))
        XCTAssertEqual(UniverseLibrary.playerSection("## Cast\n### Non-player characters\nGrukk.\n"), "")
        XCTAssertFalse(UniverseLibrary.playerSection("## Player character\nMira.\n### DM Vault\nTwist.\n").contains("Twist"))
    }

    func testAnImportedFileWithWindowsLineEndings() {
        let file = "# The Vale\r\n\r\n## Premise\r\nTone: dark, grim.\r\n\r\n## Player character\r\nMira.\r\n\r\n## DM Vault\r\nTwist.\r\n"
        let story = store.importStory(file, fileName: "vale")
        XCTAssertEqual(story.title, "The Vale")
        XCTAssertEqual(store.bible(for: story), file.replacingOccurrences(of: "\r\n", with: "\n"))
        XCTAssertEqual(store.importStory("No heading.", fileName: "vale").title, "vale")
        XCTAssertEqual(store.importStory("\u{FEFF}# The Vale\nMisty.", fileName: "vale").title, "The Vale")
        XCTAssertEqual(store.importStory("**Premise**\nFog.\n**DM Vault**\n### The duke did it\n", fileName: "vale").title, "vale")
        // One imported before this keeps its line endings, and is still read right.
        XCTAssertEqual(StoryStore.mainCharacter(in: file), "Mira")
        XCTAssertEqual(StorySoFar.page(notes: file).about, ["Tone: dark, grim."])
    }

    // MARK: Whole files

    private func playedStory() -> StoryMeta {
        let u = store.createUniverse(name: "Ashen Vale")
        store.saveUniverseBible("# Vale\nMisty.\n\n## Universe Vault\nThe cult is real.", for: u)
        let s = store.createStory(title: "Vale run", bible: "## Player character\nMira, a thief.\n\n## DM Vault\nTwist.", universe: u)
        store.saveWorld(world(), for: s)
        store.saveVisualGuide(guide(), for: s)
        try? Data([137, 80, 78, 71]).write(to: store.artDir(s).appendingPathComponent("grukk-sheet.png"))
        try? Data([137, 80, 78, 71, 1]).write(to: store.artDir(s).appendingPathComponent("tam-sheet.png"))
        store.saveVoices(["grukk": VoiceProfile(engine: .apple, voice: "deep"),
                          "mira": VoiceProfile(engine: .custom, voice: "recorded-1")], for: s)
        return s
    }

    func testExportedFileOpensInstallsAndSeedsNewStories() throws {
        let s = playedStory()
        var o = UniverseLibrary.ExportOptions(title: "Ashen Vale")
        o.penName = "Vale Maker"
        let out = try UniverseLibrary.export(story: s, store: store, options: o)
        XCTAssertTrue(out.leftOut.contains { $0.reason == .photo })
        XCTAssertTrue(out.leftOut.contains { $0.reason == .player })

        let files = try ZipStore.read(out.data)
        XCTAssertNotNil(files["art/grukk-sheet.png"])
        XCTAssertNil(files["art/tam-sheet.png"])
        XCTAssertNil(files[UniversePackage.sealedPath])
        let bible = String(decoding: try XCTUnwrap(files[UniversePackage.biblePath]), as: UTF8.self)
        XCTAssertFalse(bible.contains("cult is real"))
        XCTAssertFalse(files.keys.contains { $0.contains("chapters") || $0.contains("bible-history") })
        let everything = files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
        XCTAssertFalse(everything.contains("Twist."))               // the story's own vault never goes
        XCTAssertFalse(everything.contains("Secretly bankrupt"))

        // Someone else's phone.
        let other = StoryStore(root: folder.appendingPathComponent("Other/Stories"))
        let opened = try UniverseLibrary.open(out.data)
        XCTAssertEqual(opened.manifest.penName, "Vale Maker")
        XCTAssertEqual(opened.manifest.highlights.designs, ["Orrin heron"])
        let installed = try UniverseLibrary.install(opened, store: other)
        XCTAssertFalse(installed.updated)
        let fresh = other.createStory(title: "New run", bible: "", universe: installed.universe)
        XCTAssertEqual(Set(other.visualGuide(for: fresh).entries.map(\.key)), ["grukk", "heron"])
        XCTAssertEqual(other.world(for: fresh).entry("house-orrin")?.name, "House Orrin")
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.artDir(fresh).appendingPathComponent("grukk-sheet.png").path))
        XCTAssertEqual(other.voices(for: fresh)["grukk"]?.voice, "deep")
    }

    /// The file's cover is a place whose picture goes in the file anyway, never one that stays behind.
    func testTheCoverIsAPlaceThatGoesInTheFile() throws {
        let s = playedStory()
        XCTAssertNil(try ZipStore.read(UniverseLibrary.export(story: s, store: store, options: .init(title: "Ashen Vale")).data)[UniversePackage.coverPath],
                     "a person's sheet is no cover")
        var w = store.world(for: s)
        var quay = WorldEntry(id: "lantern-quay", kind: .place, name: "Lantern Quay")
        quay.known = "Where the boats come in."
        quay.revealed = true
        w.entries.append(quay)
        store.saveWorld(w, for: s)
        var guide = store.visualGuide(for: s)
        var look = VisualEntry(key: "lantern-quay", kind: "place", name: "Lantern Quay", look: "Lamps over black water")
        look.referenceImage = "quay.png"
        guide.entries.append(look)
        store.saveVisualGuide(guide, for: s)
        let picture = Data([137, 80, 78, 71, 7])
        try picture.write(to: store.artDir(s).appendingPathComponent("quay.png"))
        let files = try ZipStore.read(UniverseLibrary.export(story: s, store: store, options: .init(title: "Ashen Vale")).data)
        XCTAssertEqual(files["art/quay.png"], picture)
        XCTAssertEqual(files[UniversePackage.coverPath], picture)
    }

    func testAPlaceWithAPictureIsNamedAndCountedOnce() {
        var world = World(), guide = VisualGuide()
        world.entries = [WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley.", common: true),
                         WorldEntry(id: "mill", kind: .place, name: "The Old Mill", known: "It still turns.", common: true)]
        guide.entries = [VisualEntry(key: "vale", kind: "place", name: "ashen vale", look: "mist between low hills"),
                         VisualEntry(key: "ford", kind: "place", name: "Stone Ford", look: "flat stones in a brown river")]
        XCTAssertEqual(UniverseLibrary.placeNames(world: world, guide: guide), ["Ashen Vale", "The Old Mill", "Stone Ford"])
        XCTAssertEqual(UniverseLibrary.highlights(world: world, guide: guide).places, ["Ashen Vale", "The Old Mill", "Stone Ford"])
    }

    func testRecordedVoicesNeverGo() throws {
        let s = playedStory()
        var o = UniverseLibrary.ExportOptions(title: "Ashen Vale")
        o.readyMade = ["mira"]
        var access = UniverseLibrary.VoiceAccess()
        access.isRecorded = { $0 == "recorded-1" }
        let out = try UniverseLibrary.export(story: s, store: store, options: o, voices: access)
        XCTAssertTrue(out.leftOut.contains { $0.reason == .recordedVoice })
        let files = try ZipStore.read(out.data)
        let cast = try JSONDecoder().decode([String: VoiceProfile].self, from: try XCTUnwrap(files[UniversePackage.voicesPath]))
        XCTAssertNil(cast["mira"])
    }

    func testSealedSecretsReachTheDMOnTheOtherPhone() throws {
        let s = playedStory()
        var o = UniverseLibrary.ExportOptions(title: "Ashen Vale")
        o.secrets = .sealed
        let out = try UniverseLibrary.export(story: s, store: store, options: o)
        XCTAssertEqual(out.manifest.counts.sealed, 2)
        let files = try ZipStore.read(out.data)
        XCTAssertFalse(String(decoding: try XCTUnwrap(files[UniversePackage.sealedPath]), as: UTF8.self).contains("bankrupt"))

        let other = StoryStore(root: folder.appendingPathComponent("Other/Stories"))
        let installed = try UniverseLibrary.install(try UniverseLibrary.open(out.data), store: other)
        let fresh = other.createStory(title: "New run", bible: "", universe: installed.universe)
        XCTAssertEqual(other.world(for: fresh).entry("house-orrin")?.secret, "Secretly bankrupt.")
        XCTAssertTrue(other.universeBible(installed.universe).contains("cult is real"))
    }

    func testAChangedFileIsRefused() throws {
        let out = try UniverseLibrary.export(story: playedStory(), store: store, options: .init(title: "Ashen Vale"))
        var files = try ZipStore.read(out.data)
        files[UniversePackage.worldPath] = Data("{\"entries\":[]}".utf8)
        XCTAssertThrowsError(try UniverseLibrary.open(ZipStore.write(files)))
    }

    func testANewerFormatAsksForAnUpdate() throws {
        var m = UniverseManifest(title: "Future")
        m.formatVersion = UniverseManifest.currentFormat + 1
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        var files = [UniversePackage.manifestPath: try e.encode(m)]
        XCTAssertThrowsError(try UniversePackage.check(&files)) { XCTAssertEqual($0 as? UniversePackage.Problem, .newer(m.formatVersion)) }
        m.formatVersion = UniverseManifest.currentFormat - 1
        files = [UniversePackage.manifestPath: try e.encode(m)]
        XCTAssertThrowsError(try UniversePackage.check(&files)) { XCTAssertEqual($0 as? UniversePackage.Problem, .older) }
    }

    func testExportingAgainMovesUpAVersionAndUpdatesTheOtherCopy() throws {
        let s = playedStory()
        let first = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Ashen Vale"))
        store.markExported(first.manifest, from: s)
        var w = store.world(for: s)
        w.entries.append(WorldEntry(id: "bridge", kind: .place, name: "Grey Bridge", known: "Old stones.", common: true))
        store.saveWorld(w, for: s)
        let second = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Ashen Vale"))
        XCTAssertEqual(second.manifest.id, first.manifest.id)
        XCTAssertEqual(second.manifest.version, 2)

        let other = StoryStore(root: folder.appendingPathComponent("Other/Stories"))
        let one = try UniverseLibrary.install(try UniverseLibrary.open(first.data), store: other)
        let two = try UniverseLibrary.install(try UniverseLibrary.open(second.data), store: other)
        XCTAssertTrue(two.updated)
        XCTAssertEqual(two.universe.id, one.universe.id)
        XCTAssertNotNil(other.universeCanon(two.universe, era: nil)?.world.entry("bridge"))
        XCTAssertEqual(other.universes().count, 1)
        XCTAssertThrowsError(try UniverseLibrary.install(try UniverseLibrary.open(first.data), store: other))   // older
    }

    func testThreeWayCompare() {
        let base = ["a": 1, "b": 1, "c": 1, "d": 1]
        let mine = ["a": 1, "b": 2, "c": 2, "d": 1, "e": 5]
        let theirs = ["a": 2, "b": 1, "c": 3, "f": 9]
        let o = UniverseRules.compare(base: base, mine: mine, theirs: theirs)
        XCTAssertEqual(o["a"], .takeTheirs)
        XCTAssertEqual(o["b"], .keepMine)
        XCTAssertEqual(o["c"], .conflict)
        XCTAssertEqual(o["d"], .removedByThem)
        XCTAssertEqual(o["e"], .same)
        XCTAssertEqual(o["f"], .added)
    }

    func testDependenciesFollowDesignAndSeatLinks() {
        let deps = UniverseRules.dependencies(of: ["house-orrin"], in: world())
        XCTAssertTrue(deps.contains("orrin-sigil"))
        XCTAssertFalse(deps.contains("cult"))                       // sworn to passes nothing
    }

    func testKidsOnlyCeilingReachesTheDM() throws {
        var o = UniverseLibrary.ExportOptions(title: "Bumbleberry Hills")
        o.ceiling = .kidsOnly
        let out = try UniverseLibrary.export(story: playedStory(), store: store, options: o)
        let other = StoryStore(root: folder.appendingPathComponent("Other/Stories"))
        let installed = try UniverseLibrary.install(try UniverseLibrary.open(out.data), store: other)
        let fresh = other.createStory(title: "Picnic", bible: "", universe: installed.universe)
        XCTAssertTrue(other.universeContext(for: fresh)?.contains("for children") == true)
    }

    // MARK: Names inside someone else's file

    func testPictureNamesFromAFileNeverReachOtherFiles() throws {
        var m = UniverseManifest(title: "Crooked Isles")
        m.secrets = .sealed
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        var good = VisualEntry(key: "warden", kind: "character", name: "The Warden", look: "a tall woman in grey")
        good.referenceImage = "warden.png"
        good.sheet = true
        var sneaky = VisualEntry(key: "thief", kind: "character", name: "The Thief", look: "a hooded man")
        sneaky.referenceImage = "../world.json"
        sneaky.sheet = true
        var missing = VisualEntry(key: "ghost", kind: "character", name: "The Ghost", look: "pale")
        missing.referenceImage = "not-in-the-file.png"
        var layered = VisualEntry(key: "wolf", kind: "character", name: "The Wolf", look: "grey fur")
        layered.layers = [LookLayer(id: "scar", label: "Scar", type: .injury, start: StoryMoment(chapter: 1, turn: 0),
                                    lasts: .permanent, paint: .onTop, sheet: "../../Stories/other/bible.md")]
        var guide = VisualGuide()
        guide.entries = [good, sneaky, missing, layered]
        var place = WorldEntry(id: "isle", kind: .land, name: "Crooked Isle", known: "Rocks and gulls.", common: true)
        place.picture = "../../../bible.md"
        var hidden = WorldEntry(id: "vault", kind: .place, name: "The Drowned Vault", known: "Under the isle.")
        hidden.picture = "..\\..\\world.json"
        let data = try UniverseLibrary.pack(m, world: World(entries: [place]), sealed: [hidden], guide: guide,
                                            art: ["warden.png": png])
        let installed = try UniverseLibrary.install(try UniverseLibrary.open(data), store: store)
        let seed = store.seedDir(installed.universe)
        let looks = try XCTUnwrap(store.load(VisualGuide.self, seed.appendingPathComponent("looks.json")))
        let byKey = Dictionary(uniqueKeysWithValues: looks.entries.map { ($0.key, $0) })
        XCTAssertEqual(byKey["warden"]?.referenceImage, "warden.png", "a picture that is in the file stays")
        XCTAssertNil(byKey["thief"]?.referenceImage)
        XCTAssertNil(byKey["thief"]?.sheet, "no sheet without its picture")
        XCTAssertNil(byKey["ghost"]?.referenceImage, "a name of a picture the file doesn't have is dropped")
        XCTAssertNil(byKey["wolf"]?.layers?.first?.sheet)
        let world = try XCTUnwrap(store.load(World.self, seed.appendingPathComponent("world.json")))
        XCTAssertTrue(world.entries.allSatisfy { $0.picture == nil }, "open and sealed entries alike")
    }

    func testPictureFileNamesStayInsideTheStory() {
        let s = store.createStory(title: "Test", bible: "")
        let art = store.artDir(s).standardizedFileURL.path
        for name in ["../world.json", "../../other/bible.md", "..", ".", "", "a/b/c.png", "..\\x.png"] {
            let url = store.imageURL(name, story: s).standardizedFileURL
            XCTAssertEqual(url.deletingLastPathComponent().path, art, name)
        }
        XCTAssertEqual(store.imageURL("scene-1.jpg", story: s).lastPathComponent, "scene-1.jpg")
    }

    func testAnOversizedFileIsRefusedBeforeReading() throws {
        let url = folder.appendingPathComponent("huge.atworld")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(UniverseLibrary.maxFileBytes + 1))   // sparse: no real disk used
        try handle.close()
        XCTAssertThrowsError(try UniverseLibrary.open(url: url)) { error in
            XCTAssertTrue(String(describing: error).contains("too big"))
        }
    }
}
