import Foundation
import XCTest
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Our signature on a universe file, and what each kind of file may change on a phone. The keys are made here and
/// thrown away; every name is made up.
final class OfficialSealTests: XCTestCase {
    private typealias Key = Curve25519.Signing.PrivateKey
    private let main = Key(), spare = Key()
    private var folder: URL!
    private var store: StoryStore!
    private let id = UUID()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("official-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func text(_ k: Key) -> String { k.publicKey.rawRepresentation.base64EncodedString() }
    private var keys: OfficialKeys { OfficialKeys(main: text(main), spare: text(spare)) }
    private var retired: OfficialKeys { OfficialKeys(main: nil, spare: text(spare)) }

    private func signature(_ data: Data, by key: Key, kind: OfficialSeal.Kind = .universe, mark: String = "official") throws -> Data {
        let signed = try key.signature(for: OfficialSeal.message(kind, mark: mark, text: data))
        return try JSONEncoder().encode(OfficialSeal.Signature(kind: kind.rawValue, mark: mark, signature: signed))
    }

    private func file(_ version: Int, signedBy key: Key? = nil, mark: String = "official", mill: String = "A mill.") throws -> Data {
        let plain = try StoryPlantingTests.universeFile(id: id, version: version, mill: mill, orla: "red coat", picture: "orla.png")
        guard let key else { return plain }
        var files = try ZipStore.read(plain)
        files[OfficialSeal.path] = try signature(try XCTUnwrap(files[UniversePackage.manifestPath]), by: key, mark: mark)
        return ZipStore.write(files)
    }

    private func plan(_ data: Data, curated: Bool = false) throws -> UniverseLibrary.Plan {
        UniverseLibrary.plan(for: try UniverseLibrary.open(data, keys: keys), store: store, curated: curated, keys: keys)
    }

    @discardableResult
    private func add(_ data: Data, curated: Bool = false) throws -> UniverseMeta {
        try UniverseLibrary.install(try UniverseLibrary.open(data, keys: keys), store: store, curated: curated, keys: keys).universe
    }

    private func mill(_ u: UniverseMeta) -> String? {
        store.load(World.self, store.seedDir(u).appendingPathComponent("world.json"))?.entries.first { $0.id == "mill" }?.known
    }

    // MARK: The signature

    func testASignatureFitsOnlyWhatItWasMadeFor() throws {
        let words = Data("{\"a\": 1}".utf8), good = try signature(words, by: main)
        func check(_ s: Data?, _ kind: OfficialSeal.Kind = .universe, _ d: Data? = nil, _ k: OfficialKeys? = nil) -> OfficialSeal.Result {
            OfficialSeal.check(s, kind: kind, text: d ?? words, keys: k ?? keys)
        }
        XCTAssertEqual(check(good), .signed(.official))
        XCTAssertEqual(check(try signature(words, by: spare)), .signed(.official))
        XCTAssertEqual(check(nil), .none)
        XCTAssertEqual(check(good, .universe, Data("{\"a\": 2}".utf8)), .broken, "the text was changed")
        XCTAssertEqual(check(good, .list), .broken, "one kind isn't the other")
        XCTAssertEqual(check(try signature(words, by: Key())), .broken, "somebody else's key")
        XCTAssertEqual(check(good, .universe, words, retired), .broken, "the main key was taken back")
        XCTAssertEqual(check(try signature(words, by: spare), .universe, words, retired), .signed(.official))
        XCTAssertEqual(check(Data("nonsense".utf8)), .broken)
        XCTAssertEqual(check(try signature(words, by: main, mark: "hosted")), .signed(nil), "a mark this version doesn't know")
        XCTAssertEqual(check(good, .universe, words, OfficialKeys(main: "", spare: "$(LIBRARY_KEY_SPARE)")), .none, "a build without keys")

        var other = try JSONDecoder().decode(OfficialSeal.Signature.self, from: good)
        other.mark = "hosted"
        XCTAssertEqual(check(try JSONEncoder().encode(other)), .broken, "the mark is signed too")
        let long = try signature(Data("x\ny".utf8), by: main)
        var moved = try JSONDecoder().decode(OfficialSeal.Signature.self, from: long)
        moved.mark = "official\nx"
        XCTAssertEqual(check(try JSONEncoder().encode(moved), .universe, Data("y".utf8)), .broken, "a mark is one word")
    }

    func testTheWordsOfAMessageStay() {
        // The script that signs writes the same bytes.
        XCTAssertEqual(String(decoding: OfficialSeal.message(.universe, mark: "official", text: Data("{}".utf8)), as: UTF8.self),
                       "adventure-together universe v1 official\n{}")
    }

    func testOurNameIsKnownHoweverItsWritten() {
        for pen in ["Adventure Together", "adventure together", "ADVENTURE_TOGETHER!", "Ádventure Tögether", "Adventure Together Team", " Official ",
                    "\u{0410}dventure T\u{043E}gether", "Adven\u{200D}ture Together", "Adventure T0gether", "Off\u{0456}cial"] {
            XCTAssertTrue(OfficialSeal.isOurName(pen), pen)
        }
        for pen in [nil, "", "\u{0412}\u{0435}\u{0440}\u{0430}", "Vale Maker", "Adventure Club", "An Official Nobody"] { XCTAssertFalse(OfficialSeal.isOurName(pen), pen ?? "none") }
    }

    func testAChangedSignedFileDoesntOpen() throws {
        var files = try ZipStore.read(file(2))
        files[OfficialSeal.path] = try ZipStore.read(file(1, signedBy: main))[OfficialSeal.path]
        XCTAssertThrowsError(try UniverseLibrary.open(ZipStore.write(files), keys: keys)) {
            XCTAssertTrue($0.localizedDescription.hasPrefix("Our signature on this file doesn't fit"), $0.localizedDescription)
        }
        XCTAssertThrowsError(try UniverseLibrary.open(file(1, signedBy: Key()), keys: keys))
        XCTAssertNil(try UniverseLibrary.open(file(1, signedBy: main, mark: "hosted"), keys: keys).mark)
    }

    // MARK: What a file may change

    func testSignedAndNewIsOfficial() throws {
        XCTAssertEqual(try plan(file(1, signedBy: main)).kind, .add)
        let u = try add(file(1, signedBy: main))
        XCTAssertTrue(store.isOfficial(u, keys: keys))
        XCTAssertFalse(store.isOfficial(u, keys: retired), "the mark goes with the key")
        XCTAssertEqual(store.received(u)?.curated, false, "never stored")
        XCTAssertEqual(try plan(file(1, signedBy: main)).kind, .same)
        XCTAssertEqual(try plan(file(2, signedBy: main)).kind, .update)
        XCTAssertEqual(try add(file(2, signedBy: spare)).id, u.id)
        XCTAssertTrue(store.isOfficial(u, keys: keys))
        XCTAssertEqual(try plan(file(1, signedBy: main)).kind, .older)
        XCTAssertThrowsError(try add(file(1, signedBy: main)))
    }

    func testSignedMakesAPersonsCopyOfficial() throws {
        let u = try add(file(2))
        XCTAssertFalse(store.isOfficial(u, keys: keys))
        XCTAssertEqual(try plan(file(2, signedBy: main)).kind, .makeOfficial)
        XCTAssertEqual(try add(file(2, signedBy: main)).id, u.id)
        XCTAssertTrue(store.isOfficial(u, keys: keys))
        XCTAssertEqual(store.universes().count, 1)
    }

    func testAHighNumberDoesntKeepOursOut() throws {
        let u = try add(file(999_999, mill: "Theirs."))
        XCTAssertEqual(try plan(file(1, signedBy: main)).kind, .makeOfficial)
        XCTAssertEqual(try add(file(1, signedBy: main)).id, u.id)
        XCTAssertTrue(store.isOfficial(u, keys: keys))
        XCTAssertEqual(mill(u), "A mill.")
        XCTAssertEqual(store.seedNumber(u), 1)
        XCTAssertEqual(try plan(file(2, signedBy: main)).kind, .update)
        XCTAssertTrue(try plan(file(999_999)).beside, "from now on it's kept apart")
    }

    func testOursTakesItsOwnTitleBack() throws {
        func titled(_ title: String, _ key: Key?) throws -> Data {
            var m = UniverseManifest(title: title)
            m.id = id
            let plain = try UniverseLibrary.pack(m, world: World(), guide: VisualGuide())
            guard let key else { return plain }
            var files = try ZipStore.read(plain)
            files[OfficialSeal.path] = try signature(try XCTUnwrap(files[UniversePackage.manifestPath]), by: key)
            return ZipStore.write(files)
        }
        try add(titled("Not Hollow Fen", nil))
        XCTAssertEqual(try add(titled("Hollow Fen", main)).name, "Hollow Fen")
        XCTAssertEqual(store.universes().map(\.name), ["Hollow Fen"])

        store = StoryStore(root: folder.appendingPathComponent("named/Stories"))
        var u = try add(titled("Not Hollow Fen", nil))
        u.name = "Our Fen"
        store.save(u)
        try add(titled("Hollow Fen", main))
        XCTAssertEqual(store.universes().map(\.name), ["Our Fen"], "the player's own name stays")
    }

    func testWhatTheAppBringsIsOfferedUntilItsHere() throws {
        func offered(_ version: Int) throws -> Bool {
            UniverseLibrary.isOffered(try UniverseLibrary.open(file(version), keys: keys), store: store, keys: keys)
        }
        XCTAssertTrue(try offered(1))
        let u = try add(file(2), curated: true)
        XCTAssertFalse(try offered(2))
        XCTAssertFalse(try offered(1))
        XCTAssertTrue(try offered(3))
        // A restored backup has it without our mark: the same number brings the mark back.
        for url in [store.seedInfoURL(u), store.libraryURL(u)] {
            try XCTUnwrap(UniverseLibrary.withoutOurMark(url.path, Data(contentsOf: url))).write(to: url)
        }
        XCTAssertTrue(try offered(2))
        try add(file(2), curated: true)
        XCTAssertTrue(store.isOfficial(u, keys: keys))
        XCTAssertFalse(try offered(2))
    }

    func testUnsignedUpdatesAPersonsCopy() throws {
        let u = try add(file(1))
        XCTAssertEqual(try plan(file(2)).kind, .update)
        XCTAssertEqual(try add(file(2, mill: "Burnt down.")).id, u.id)
        XCTAssertEqual(mill(u), "Burnt down.")
        XCTAssertFalse(store.isOfficial(u, keys: keys))
    }

    func testUnsignedNeverTouchesOurs() throws {
        for curated in [false, true] {
            store = StoryStore(root: folder.appendingPathComponent("\(curated)/Stories"))
            let ours = try add(file(1, signedBy: curated ? nil : main), curated: curated)
            let there = try plan(file(9))
            XCTAssertEqual(there.kind, .add)
            XCTAssertTrue(there.beside)
            let theirs = try add(file(9, mill: "Theirs."))
            XCTAssertNotEqual(theirs.id, ours.id)
            XCTAssertEqual(mill(ours), "A mill.")
            XCTAssertTrue(store.isOfficial(ours, keys: keys))
            XCTAssertFalse(store.isOfficial(theirs, keys: keys))

            // Its next one updates it, and ours still gets ours.
            XCTAssertEqual(try plan(file(10)).kind, .update)
            XCTAssertEqual(try add(file(10, mill: "Theirs again.")).id, theirs.id)
            XCTAssertEqual(try plan(file(9)).kind, .older)
            XCTAssertEqual(try add(file(2, signedBy: main, mill: "Ours again.")).id, ours.id)
            XCTAssertEqual([mill(ours), mill(theirs)], ["Ours again.", "Theirs again."])
            XCTAssertEqual(store.universes().count, 2)

            store.delete(ours)
            XCTAssertEqual(try plan(file(11)).universe?.id, theirs.id, "no third one once ours is gone")
        }
    }

    func testOneMadeHereStaysAsItIs() throws {
        let s = store.createStory(title: "Mine", bible: "", universe: store.createUniverse(name: "Made here"))
        store.saveWorld(World(entries: [WorldEntry(id: "vale", kind: .land, name: "Ashen Vale", known: "A misty valley.", common: true)]), for: s)
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Made here"))
        store.markExported(shared.manifest, from: s)
        var files = try ZipStore.read(shared.data)
        XCTAssertEqual(try plan(shared.data).kind, .yours)
        files[OfficialSeal.path] = try signature(try XCTUnwrap(files[UniversePackage.manifestPath]), by: main)
        XCTAssertEqual(try plan(ZipStore.write(files)).kind, .yours)
        XCTAssertThrowsError(try add(ZipStore.write(files)))
    }

    func testAShareFromOursIsThePlayers() throws {
        let u = try add(file(1, signedBy: main))
        let s = store.createStory(title: "New run", bible: "", universe: u)
        XCTAssertThrowsError(try UniverseLibrary.export(story: s, store: store, options: .init(title: "Mine", penName: "Adventure Together")))
        let shared = try UniverseLibrary.export(story: s, store: store, options: .init(title: "Mine"))
        store.markExported(shared.manifest, from: s)
        XCTAssertEqual(try plan(shared.data).kind, .yours)
        XCTAssertFalse(try plan(shared.data).beside)
        XCTAssertTrue(try plan(file(5)).beside, "ours is still protected")
    }

    func testASealedPartOpensInAUniverseKeptApart() throws {
        try add(file(1, signedBy: main))
        var m = UniverseManifest(title: "Hollow Fen")
        m.id = id
        m.version = 2
        m.secrets = .sealed
        let data = try UniverseLibrary.pack(m, world: World(entries: [WorldEntry(id: "mill", kind: .place, name: "Old Mill", known: "A mill.", common: true)]),
                                            sealed: [WorldEntry(id: "cellar", kind: .place, name: "Cellar", known: "", common: false)], guide: VisualGuide())
        let u = try add(data)
        let world = try XCTUnwrap(store.load(World.self, store.seedDir(u).appendingPathComponent("world.json")))
        XCTAssertEqual(Set(world.entries.map(\.id)), ["mill", "cellar"])
    }

    // MARK: A restored backup

    func testABackupBringsNoMark() throws {
        for curated in [false, true] {
            store = StoryStore(root: folder.appendingPathComponent("\(curated)/Stories"))
            let u = try add(file(1, signedBy: curated ? nil : main), curated: curated)
            let root = store.dir(u)
            let paths = try XCTUnwrap(FileManager.default.enumerator(atPath: root.path)).compactMap { $0 as? String }
            for path in paths {
                let url = root.appendingPathComponent(path)
                guard let data = try? Data(contentsOf: url) else { continue }          // a folder
                if let kept = UniverseLibrary.withoutOurMark("Universes/x/" + path, data) { try kept.write(to: url) }
                else { try FileManager.default.removeItem(at: url) }
            }
            XCTAssertFalse(store.isOfficial(u, keys: keys))
            XCTAssertEqual(store.received(u)?.manifest.version, 1, "the rest is still there")
            XCTAssertEqual(try plan(file(1, signedBy: main)).kind, .makeOfficial, "a file of ours brings it back")
        }
        XCTAssertNil(UniverseLibrary.withoutOurMark("Universes/x/.seed-old/Signature.JSON", Data()))
        XCTAssertNil(UniverseLibrary.withoutOurMark("Universes/x/library.json", Data("half".utf8)))
        XCTAssertEqual(UniverseLibrary.withoutOurMark("Universes/x/seed/world.json", Data("w".utf8)), Data("w".utf8))
    }
}
