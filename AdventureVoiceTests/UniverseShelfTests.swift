import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A universe's page read from its files: what it shows, what it never shows, and that looking changes nothing.
/// Every name here is made up.
final class UniverseShelfTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!
    private let png = Data([137, 80, 78, 71])

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("universe-page-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func world() -> World {
        World(entries: [
            WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley. Few leave.", common: true),
            WorldEntry(id: "house-orrin", kind: .house, name: "House Orrin", known: "Lords of the vale.", secret: "Secretly bankrupt.",
                       common: true),
            WorldEntry(id: "cult", kind: .faction, name: "The Quiet Hand", known: "Whispered of.", secret: "Runs the vale from below.",
                       picture: "cult-card.png"),
            WorldEntry(id: "cult-sign", kind: .design, name: "Quiet Hand sigil", known: "A closed fist.", common: true),
            WorldEntry(id: "wren", kind: .person, name: "Wren Dovey", known: "Sells maps.", revealed: true,
                       knownBy: [WorldEntry.Knowing(character: "mira")]),
            WorldEntry(id: "grukk", kind: .person, name: "Grukk", known: "The gatekeeper.", revealed: true),
            WorldEntry(id: "old-lord", kind: .ruler, name: "Lord Bram", known: "The old lord.", common: true, status: .dead),
        ])
    }

    private func guide() -> VisualGuide {
        func look(_ key: String, _ kind: String, _ name: String) -> VisualEntry {
            var v = VisualEntry(key: key, kind: kind, name: name, look: "as told")
            v.referenceImage = key + ".png"
            return v
        }
        return VisualGuide(style: "ink", entries: [look("grukk", "character", "Grukk"), look("mira", "character", "Mira"),
                                                   look("cult-sign", SharedDesignRules.kind, "Quiet Hand sigil"),
                                                   look("cult-den", "place", "The Quiet Hand")])
    }

    private func played(in u: UniverseMeta, _ title: String = "Vale run") -> StoryMeta {
        let s = store.createStory(title: title, bible: "## Player character\nMira, a thief.\n\n## DM Vault\nThe twist is Wren.", universe: u)
        store.saveWorld(world(), for: s)
        store.saveVisualGuide(guide(), for: s)
        for f in ["grukk.png", "mira.png", "cult-sign.png", "cult-den.png", "cult-card.png"] {
            try? png.write(to: store.artDir(s).appendingPathComponent(f))
        }
        return s
    }

    private func read(_ u: UniverseMeta) -> UniverseShelf {
        UniverseShelf.read(u, stories: store.stories().filter { $0.universeID == u.id }, store: store)
    }

    private func names(_ page: UniverseShelf) -> [String] { page.sections.flatMap { $0.cards.map(\.name) } }

    /// Every file under the stories and the universes, with its bytes.
    private func files() -> [String: Data] {
        var out: [String: Data] = [:]
        for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)! {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            out[url.path] = isDir.boolValue ? Data() : (try? Data(contentsOf: url)) ?? Data("unreadable".utf8)
        }
        return out
    }

    private func made() throws -> UniverseMeta {
        var m = UniverseManifest(title: "Ashen Vale")
        m.blurb = "A valley under ash. Told in full."
        m.penName = "Vale Maker"
        m.secrets = .sealed
        let split = UniverseRules.split(world(), mode: .sealed)
        var looks = guide()
        looks.entries.removeAll { $0.key.hasPrefix("cult") }
        looks.entries[0].card = KindCard(source: "Some Famous Saga")
        let data = try UniverseLibrary.pack(m, world: split.world, sealed: split.sealed, guide: looks,
                                            bible: "# Vale\nMisty.", art: ["grukk.png": png, "mira.png": png])
        return try UniverseLibrary.install(UniverseLibrary.open(data), store: store).universe
    }

    // MARK: What it shows

    func testAUniverseMadeHereShowsItsLatestStorysWorld() throws {
        let u = store.createUniverse(name: "Ashen Vale")
        store.saveUniverseBible("# Vale\nA valley under ash.\n\n## Universe Vault\nThe cult is real.", for: u)
        let s = played(in: u)
        let page = read(u)
        XCTAssertEqual(page.from, "Yours")
        XCTAssertEqual(page.about, "A valley under ash.")
        XCTAssertEqual(page.takenFrom, "Vale run")
        XCTAssertTrue(page.fromLatest)
        XCTAssertEqual(page.sections.map(\.title), ["Who lives here", "Where you can go"])
        XCTAssertEqual(names(page), ["House Orrin", "Grukk", "Ashen Vale"])
        XCTAssertEqual(page.sections[0].cards[1].picture, store.imageURL("grukk.png", story: s))
        XCTAssertEqual(page.sections[1].cards[0].line, "A misty valley.")
        XCTAssertEqual(page.hidden, 0)                  // only a universe with a file counts what it hides
        XCTAssertFalse(page.hasLooks)
        XCTAssertFalse(page.sections[1].hasPictures)

        // A picture whose file is gone isn't pointed at.
        try FileManager.default.removeItem(at: store.imageURL("grukk.png", story: s))
        XCTAssertNil(read(u).sections[0].cards[1].picture)
    }

    func testAUniverseFromAFileShowsExactlyItsOpenEntries() throws {
        let u = try made()
        _ = played(in: u, "Another run")                // its own stories don't change what the file holds
        let page = read(u)
        XCTAssertEqual(page.from, "From Vale Maker")
        XCTAssertTrue(page.fanWorld)
        XCTAssertEqual(page.about, "A valley under ash. Told in full.")
        XCTAssertNil(page.takenFrom)
        XCTAssertEqual(names(page), ["House Orrin", "Grukk", "Ashen Vale"])
        XCTAssertEqual(page.hidden, 2)                  // the faction and the map seller, never by name
        XCTAssertTrue(page.hasLooks)
        let picture = try XCTUnwrap(page.sections[0].cards[1].picture)
        XCTAssertTrue(picture.path.hasPrefix(store.seedDir(u).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: picture.path))
    }

    func testABrandNewUniverseIsBare() {
        let page = read(store.createUniverse(name: "Empty"))
        XCTAssertTrue(page.isBare)
        XCTAssertEqual(page, UniverseShelf())
    }

    /// The page and "Share universe" go through the same filter, so they name the same entries.
    func testThePageShowsNoMoreThanASharedFile() throws {
        let u = store.createUniverse(name: "Ashen Vale")
        let s = played(in: u)
        let files = try ZipStore.read(UniverseLibrary.export(story: s, store: store, options: .init(title: "Vale", secrets: .sealed)).data)
        let open = try JSONDecoder().decode(World.self, from: XCTUnwrap(files[UniversePackage.worldPath]))
        let page = read(u)
        XCTAssertTrue(Set(names(page)).isSubset(of: Set(open.entries.map(\.name))))
        for c in page.sections.flatMap(\.cards) {
            if let p = c.picture { XCTAssertNotNil(files[UniversePackage.artFolder + p.lastPathComponent]) }
        }
    }

    // MARK: The list

    func testWhatACardInTheListSays() throws {
        XCTAssertEqual(UniverseShelf.listing(try made(), store: store),
                       .init(from: "From Vale Maker", fanWorld: true, shared: true, line: "A valley under ash."))
        let own = store.createUniverse(name: "Harbour")
        XCTAssertEqual(UniverseShelf.listing(own, store: store), .init(from: "Yours"))
        store.saveUniverseBible("## Universe Vault\nThe cult is real.", for: own)
        XCTAssertNil(UniverseShelf.listing(own, store: store).line)
        store.saveUniverseBible("# Harbour\n\nMore boats than berths. Always.\n\n## Universe Vault\nThe cult is real.", for: own)
        XCTAssertEqual(UniverseShelf.listing(own, store: store).line, "More boats than berths.")

        let shelf = HomeShelf.full(store: store, maySee: ChapterPages.everything)
        XCTAssertEqual(shelf.universes.first { $0.id == own.id }?.listing?.line, "More boats than berths.")
        XCTAssertEqual(shelf.universes.count, 2)
    }

    func testReadingTheListChangesNoFile() throws {
        let u = try made()
        try Data("{ not a manifest".utf8).write(to: store.libraryURL(u))
        let before = files()
        XCTAssertEqual(HomeShelf.full(store: store, maySee: ChapterPages.everything).universes.count, 1)
        _ = UniverseShelf.offers([UniverseManifest(title: "New")], store: store)
        XCTAssertEqual(files(), before)
    }

    func testAnUpdateIsToldFromAUniverseThatIsntHere() throws {
        let u = try made()
        var newer = try XCTUnwrap(store.libraryInfo(for: u)).manifest
        newer.version = 4
        let new = UniverseManifest(title: "Hollow Fen")
        let offers = UniverseShelf.offers([newer, new], store: store)
        XCTAssertEqual(offers.map(\.update), [4, nil])
        XCTAssertEqual(offers.map(\.title), ["Ashen Vale", "Hollow Fen"])
    }

    // MARK: What it never shows

    func testNothingHiddenReachesThePage() throws {
        let here = store.createUniverse(name: "Vale")
        store.saveUniverseBible("# Vale\n\n## Universe Vault\nThe cult is real.", for: here)
        _ = played(in: here)
        for u in [here, try made()] {
            let said = String(describing: read(u)).lowercased()
            for secret in ["quiet hand", "cult", "bankrupt", "from below", "closed fist", "wren", "maps", "twist", "mira", "lord bram"] {
                XCTAssertFalse(said.contains(secret), "\(secret) is on the page of \(u.name)")
            }
        }
    }

    /// A player's character has a world entry too, with the picture painted from their photo.
    func testPlayersCharactersAndPhotosStayOffThePageAndOutOfTheFile() throws {
        let u = store.createUniverse(name: "Vale")
        let s = played(in: u)
        var w = world()
        w.entries += [
            WorldEntry(id: "mira", kind: .person, name: "Mira", known: "A thief of note.", common: true, picture: "mira.png"),
            WorldEntry(id: "mira-of-the-roofs", kind: .person, name: "Mira of the Roofs", aliases: ["Mira"], known: "The same thief.", common: true),
            WorldEntry(id: "kit", kind: .person, name: "Kit Farrow", known: "Plays the lute.", common: true),
            WorldEntry(id: "tam", kind: .person, name: "Tam Reed", known: "The innkeeper.", common: true, picture: "tam-card.png")]
        store.saveWorld(w, for: s)
        var g = guide()
        var tam = VisualEntry(key: "tam", kind: "character", name: "Tam Reed", look: "short")
        tam.photo = "tam-photo.jpg"
        tam.referenceImage = "tam.png"
        g.entries.append(tam)
        store.saveVisualGuide(g, for: s)
        for f in ["tam.png", "tam-card.png"] { try png.write(to: store.artDir(s).appendingPathComponent(f)) }
        store.saveParty(Party(players: [PartyPlayer(name: "Ana", character: "Kit Farrow")]), for: s)

        let page = read(u)
        XCTAssertEqual(names(page), ["House Orrin", "Grukk", "Tam Reed", "Ashen Vale"])
        XCTAssertNil(page.sections[0].cards[2].picture)

        let options = UniverseLibrary.ExportOptions(title: "Vale", secrets: .sealed)
        let out = try UniverseLibrary.export(story: s, store: store, options: options)
        let files = try ZipStore.read(out.data)
        let open = try JSONDecoder().decode(World.self, from: XCTUnwrap(files[UniversePackage.worldPath]))
        XCTAssertFalse(open.entries.contains { $0.name.contains("Mira") || $0.name.contains("Kit") })
        XCTAssertNil(open.entry("tam")?.picture)
        for f in ["mira.png", "tam.png", "tam-card.png"] { XCTAssertNil(files[UniversePackage.artFolder + f]) }
        XCTAssertTrue(out.leftOut.contains { $0.name == "Kit Farrow" && $0.reason == .player })

        // A character the host shares as ready-made goes, entry and all.
        var ready = options
        ready.readyMade = ["mira"]
        let shared = try ZipStore.read(UniverseLibrary.export(story: s, store: store, options: ready).data)
        let theirs = try JSONDecoder().decode(World.self, from: XCTUnwrap(shared[UniversePackage.worldPath]))
        XCTAssertNotNil(theirs.entry("mira"))
        XCTAssertNotNil(shared[UniversePackage.artFolder + "mira.png"])
    }

    /// A death only one character saw doesn't show by the card going away.
    func testASecretEndingDoesntShowByAbsence() {
        let u = store.createUniverse(name: "Vale")
        let s = played(in: u)
        let before = read(u)
        var w = world()
        let i = w.entries.firstIndex { $0.id == "grukk" }!
        w.entries[i].status = .dead
        w.entries[i].seenStatus = .active
        store.saveWorld(w, for: s)
        XCTAssertEqual(read(u), before)
    }

    // MARK: Looking changes nothing

    func testOpeningThePageLeavesEveryFileAsItWas() throws {
        let old = store.createUniverse(name: "From before")
        let lore = store.createStory(title: "Old lore", bible: "", universe: old)
        let entries = [LoreEntry(term: "The Reach", description: "A cold sea.")]
        try JSONEncoder().encode(entries).write(to: store.loreURL(for: lore))
        // A story in a universe with a file that has never been opened since: no note of what it took.
        let u = try made()
        let late = played(in: u)
        for f in ["planted.json", "base-world.json", "base-looks.json"] {
            try? FileManager.default.removeItem(at: store.worldURL(for: late).deletingLastPathComponent().appendingPathComponent(f))
        }
        let made = store.createUniverse(name: "Made here")
        _ = played(in: made)

        let before = files()
        XCTAssertGreaterThan(before.count, 20)
        XCTAssertTrue(read(old).sections.isEmpty)
        XCTAssertFalse(read(u).isBare)
        XCTAssertFalse(read(made).isBare)
        XCTAssertEqual(files(), before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.loreURL(for: lore).path))
    }

    /// A file this build can't read (a newer one wrote it, or it broke) stays for the story that owns it.
    func testLookingLeavesAFileThatCantBeReadAlone() throws {
        let u = store.createUniverse(name: "Vale")
        let first = played(in: u, "First")
        let newest = played(in: u, "Second")
        let broken = Data("{ not a world".utf8)
        try broken.write(to: store.worldURL(for: newest))
        try broken.write(to: store.libraryURL(u))
        let seeded = try made()
        try broken.write(to: store.seedDir(seeded).appendingPathComponent("looks.json"))
        let before = files()
        let page = UniverseShelf.read(u, stories: [newest, first], store: store)
        XCTAssertEqual(page.takenFrom, "First")
        XCTAssertFalse(page.fromLatest)
        XCTAssertTrue(read(seeded).sections.isEmpty)
        XCTAssertEqual(files(), before)
    }

    /// The latest story may still wait for its world; the one before it then speaks for the universe.
    func testAStoryWithoutAWorldYetIsPassedOver() {
        let u = store.createUniverse(name: "Vale")
        _ = played(in: u, "First")
        let newest = store.createStory(title: "Second", bible: "", universe: u)
        try? FileManager.default.removeItem(at: store.worldURL(for: newest))
        XCTAssertEqual(read(u).takenFrom, "First")
    }

    func testALargeWorldIsReadQuickly() {
        let u = store.createUniverse(name: "Vast")
        let s = store.createStory(title: "Vast run", bible: "", universe: u)
        let kinds: [WorldEntry.Kind] = [.person, .place, .house, .settlement, .creature]
        store.saveWorld(World(entries: (0..<5_000).map { i in
            WorldEntry(id: "e\(i)", kind: kinds[i % kinds.count], name: "Name \(i)", known: "Something known of it. And more.",
                       common: i % 10 != 0)
        }), for: s)
        store.saveVisualGuide(VisualGuide(style: "ink", entries: (0..<500).map {
            VisualEntry(key: "e\($0 * 3)", kind: "character", name: "Name \($0 * 3)", look: "grey")
        }), for: s)
        let start = Date()
        let page = read(u)
        let took = Date().timeIntervalSince(start)
        XCTAssertEqual(names(page).count, 4_500)
        print("A page of 5,000 entries took \(took) s")
        XCTAssertLessThan(took, 8)                      // unoptimised, on a shared machine
    }
}
