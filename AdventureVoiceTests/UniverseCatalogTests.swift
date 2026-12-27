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

/// Makes signed lists and files the way our site has them. The keys are made here and thrown away; names are made up.
struct SampleLibrary {
    typealias Key = Curve25519.Signing.PrivateKey
    let main = Key(), spare = Key()

    static func text(_ k: Key) -> String { k.publicKey.rawRepresentation.base64EncodedString() }
    var keys: OfficialKeys { OfficialKeys(main: Self.text(main), spare: Self.text(spare)) }

    static func signature(_ data: Data, by key: Key, kind: OfficialSeal.Kind, mark: String = "official") throws -> OfficialSeal.Signature {
        OfficialSeal.Signature(kind: kind.rawValue, mark: mark,
                               signature: try key.signature(for: OfficialSeal.message(kind, mark: mark, text: data)))
    }

    static func envelope(_ list: [String: Any], by signers: [Key], kind: OfficialSeal.Kind = .list) throws -> Data {
        struct Envelope: Encodable { var list: String; var signatures: [OfficialSeal.Signature] }
        let text = try JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])
        return try JSONEncoder().encode(Envelope(list: String(decoding: text, as: UTF8.self),
                                                 signatures: signers.map { try signature(text, by: $0, kind: kind) }))
    }

    static func list(_ number: Int, _ universes: [Any] = [], retired: [String] = [], blocked: [Any] = [], version: Int = 1) -> [String: Any] {
        ["format": "adventure-together-library", "formatVersion": version, "number": number, "retired": retired,
         "blocked": blocked, "universes": universes, "newField": ["later": true]]
    }

    static func cut(_ data: Data, _ parts: Int = 5) -> [Data] {
        let size = (data.count + parts - 1) / parts
        return stride(from: 0, to: data.count, by: size).map { data.subdata(in: $0..<min(data.count, $0 + size)) }
    }

    /// A file's part of the list, true to `data`.
    static func file(_ data: Data, format: Int = 1, lowestApp: String? = nil) throws -> [String: Any] {
        let manifest = try XCTUnwrap(ZipStore.read(data)[UniversePackage.manifestPath])
        var f: [String: Any] = ["format": format, "bytes": data.count, "sha256": UniversePackage.sha256(data),
                                "manifest": UniversePackage.sha256(manifest),
                                "pieces": cut(data).map { ["sha256": UniversePackage.sha256($0), "bytes": $0.count] as [String: Any] }]
        if let lowestApp { f["lowestApp"] = lowestApp }
        return f
    }

    static func entry(_ id: UUID, update: Int = 1, title: String = "Hollow Fen", files: [Any], _ more: [String: Any] = [:]) -> [String: Any] {
        (["id": id.uuidString, "kind": "free", "update": update, "title": title, "line": "A quiet fen.", "paragraph": "More about it.",
          "files": files] as [String: Any]).merging(more) { $1 }
    }

    /// A small file's part that nobody fetches.
    static var anyFile: [String: Any] { sized(4, [4]) }
    static func sized(_ bytes: Int, _ pieces: [Int], format: Int = 1) -> [String: Any] {
        let h = String(repeating: "a", count: 64)
        return ["format": format, "bytes": bytes, "sha256": h, "manifest": h,
                "pieces": pieces.map { ["sha256": h, "bytes": $0] as [String: Any] }]
    }

    /// The universe as a file with our signature inside.
    func universe(_ id: UUID, version: Int, mill: String = "A mill.", signedBy key: Key? = nil, sealed: [WorldEntry] = []) throws -> Data {
        var plain = try StoryPlantingTests.universeFile(id: id, version: version, mill: mill, orla: "red coat", picture: "orla.png")
        if !sealed.isEmpty {
            var m = UniverseManifest(title: "Hollow Fen")
            m.id = id
            m.version = version
            m.secrets = .sealed
            plain = try UniverseLibrary.pack(m, world: World(), sealed: sealed, guide: VisualGuide())
        }
        var files = try ZipStore.read(plain)
        let s = try Self.signature(try XCTUnwrap(files[UniversePackage.manifestPath]), by: key ?? main, kind: .universe)
        files[OfficialSeal.path] = try JSONEncoder().encode(s)
        return ZipStore.write(files)
    }
}

/// Which lists of our site a phone takes, and what it reads in them.
final class UniverseCatalogTests: XCTestCase {
    private let lib = SampleLibrary()

    private func accept(_ d: Data, last: UniverseCatalog.Taken? = nil, retired: Set<String> = []) throws -> UniverseCatalog.Accepted {
        try UniverseCatalog.accept(d, last: last, keys: lib.keys, retired: retired)
    }

    private func refusal(_ d: Data, last: UniverseCatalog.Taken? = nil, retired: Set<String> = []) -> UniverseCatalog.Refusal? {
        do { _ = try accept(d, last: last, retired: retired); return nil } catch { return error as? UniverseCatalog.Refusal }
    }

    func testOnlyOurSignatureCounts() throws {
        let l = SampleLibrary.list(5)
        XCTAssertEqual(try accept(SampleLibrary.envelope(l, by: [lib.main])).catalog.number, 5)
        XCTAssertEqual(try accept(SampleLibrary.envelope(l, by: [SampleLibrary.Key(), lib.spare])).catalog.number, 5)
        XCTAssertEqual(refusal(try SampleLibrary.envelope(l, by: [])), .unsafe)
        XCTAssertEqual(refusal(try SampleLibrary.envelope(l, by: [SampleLibrary.Key()])), .unsafe)
        XCTAssertEqual(refusal(try SampleLibrary.envelope(l, by: [lib.main], kind: .universe)), .unsafe)
        XCTAssertEqual(refusal(Data("<html>".utf8)), .unsafe)
        let changed = String(decoding: try SampleLibrary.envelope(l, by: [lib.main]), as: UTF8.self).replacingOccurrences(of: ":5,", with: ":6,")
        XCTAssertEqual(refusal(Data(changed.utf8)), .unsafe)
        XCTAssertEqual(refusal(Data(count: UniverseCatalog.maxBytes + 1)), .unsafe)
        XCTAssertEqual(refusal(try SampleLibrary.envelope(SampleLibrary.list(5, version: 2), by: [lib.main])), .newerApp)
    }

    func testNumbersOnlyGoUp() throws {
        let first = try SampleLibrary.envelope(SampleLibrary.list(5), by: [lib.main])
        let last = try accept(first).taken
        XCTAssertNil(refusal(first, last: last), "the same list again")
        XCTAssertNil(refusal(try SampleLibrary.envelope(SampleLibrary.list(5), by: [lib.spare]), last: last), "the same text, signed again")
        XCTAssertNil(refusal(try SampleLibrary.envelope(SampleLibrary.list(6), by: [lib.main]), last: last))
        XCTAssertEqual(refusal(try SampleLibrary.envelope(SampleLibrary.list(4), by: [lib.main]), last: last), .older)
        let other = SampleLibrary.list(5, blocked: [["id": UUID().uuidString]])
        XCTAssertEqual(refusal(try SampleLibrary.envelope(other, by: [lib.main]), last: last), .older, "the same number with other content")

        // An app with a new main key: what the old one signed last keeps nothing out.
        let new = SampleLibrary.Key(), keys = OfficialKeys(main: SampleLibrary.text(new), spare: SampleLibrary.text(lib.spare))
        XCTAssertNoThrow(try UniverseCatalog.accept(SampleLibrary.envelope(SampleLibrary.list(2), by: [new]), last: last, keys: keys, retired: []))
        let spare = try accept(SampleLibrary.envelope(SampleLibrary.list(5), by: [lib.spare])).taken
        XCTAssertThrowsError(try UniverseCatalog.accept(SampleLibrary.envelope(SampleLibrary.list(2), by: [new]), last: spare, keys: keys, retired: []))
    }

    func testOnlyTheSpareTakesTheMainKeyBack() throws {
        let gone = SampleLibrary.text(lib.main)
        let byMain = try accept(SampleLibrary.envelope(SampleLibrary.list(5, retired: [gone]), by: [lib.main]))
        XCTAssertEqual(byMain.retired, [], "the main key's word isn't enough")

        // A thief's list with a huge number doesn't keep the spare's out.
        let thief = try accept(SampleLibrary.envelope(SampleLibrary.list(9_999_999), by: [lib.main])).taken
        let back = try accept(SampleLibrary.envelope(SampleLibrary.list(6, retired: [gone]), by: [lib.spare]), last: thief)
        XCTAssertEqual(back.retired, [gone])
        XCTAssertEqual(back.taken.number, 6)
        XCTAssertEqual(refusal(try SampleLibrary.envelope(SampleLibrary.list(10_000_000), by: [lib.main]), last: back.taken, retired: back.retired), .unsafe)
        // From here on numbers count again, for the spare too.
        XCTAssertEqual(refusal(try SampleLibrary.envelope(SampleLibrary.list(3, retired: [gone]), by: [lib.spare]), last: back.taken, retired: back.retired), .older)
        // It stays taken back when a later list doesn't say so.
        XCTAssertEqual(try accept(SampleLibrary.envelope(SampleLibrary.list(7), by: [lib.spare]), last: back.taken, retired: back.retired).retired, [gone])

        XCTAssertNil(lib.keys.without([gone]).main)
        XCTAssertNotNil(lib.keys.without([gone, SampleLibrary.text(lib.spare)]).spare)
    }

    func testOneOddUniverseDoesntHideTheOthers() throws {
        let good = UUID(), two = UUID(), h = String(repeating: "A", count: 64)
        let file = SampleLibrary.anyFile
        func broken(_ key: String, _ value: Any) -> [String: Any] { SampleLibrary.entry(UUID(), files: [file], [key: value]) }
        var badHash = file
        badHash["sha256"] = h
        let list: [Any] = [
            "words", ["id": UUID().uuidString], broken("kind", "sold"), broken("title", "  "), broken("update", 0), broken("ceiling", "teensOnly"),
            SampleLibrary.entry(UUID(), files: []), SampleLibrary.entry(UUID(), files: [badHash]),
            SampleLibrary.entry(UUID(), files: [SampleLibrary.sized(5, [4])]),
            SampleLibrary.entry(UUID(), files: [SampleLibrary.sized(60_000_000, [30_000_000, 30_000_000])]),
            SampleLibrary.entry(UUID(), files: [SampleLibrary.sized(4, [-4, 8])]),
            SampleLibrary.entry(good, files: [file], ["tone": "loud", "cover": ["sha256": "../../x", "bytes": 3], "date": "2026-12-20T00:00:00.500Z",
                                                     "whatsNew": "A lamp.", "ceiling": "kidsOnly", "somethingNew": [1, 2]]),
            SampleLibrary.entry(good, title: "Twice", files: [file]),
            SampleLibrary.entry(two, title: String(repeating: "x", count: 500), files: [file]),
        ]
        let c = try accept(SampleLibrary.envelope(SampleLibrary.list(1, list), by: [lib.main])).catalog
        XCTAssertEqual(c.universes.map(\.id), [good, two])
        XCTAssertEqual(c.unread.count, 10, "each one with an id, and none that could be read")
        XCTAssertTrue(c.unread.isDisjoint(with: [good, two]))
        let e = try XCTUnwrap(c.universes.first)
        XCTAssertEqual(e.title, "Hollow Fen")
        XCTAssertNil(e.tone)
        XCTAssertNil(e.cover)
        XCTAssertNotNil(e.date, "with parts of a second too")
        XCTAssertEqual(e.whatsNew, "A lamp.")
        XCTAssertEqual(e.ceiling, .kidsOnly)
        XCTAssertEqual(c.universes.last?.title.count, 80)
    }

    func testABlockedUniverseIsntListed() throws {
        let id = UUID()
        let l = SampleLibrary.list(1, [SampleLibrary.entry(id, files: [SampleLibrary.anyFile])], blocked: [["id": id.uuidString, "reason": "A complaint."], 7])
        let c = try accept(SampleLibrary.envelope(l, by: [lib.main])).catalog
        XCTAssertEqual(c.blocked, [id: "A complaint."])
        XCTAssertEqual(c.universes, [])
    }

    func testTheNewestFileThisAppCanOpen() throws {
        func pick(_ files: [[String: Any]], app: String = "2.0.1") throws -> Int? {
            let l = SampleLibrary.list(1, [SampleLibrary.entry(UUID(), files: files)])
            return try accept(SampleLibrary.envelope(l, by: [lib.main])).catalog.universes.first?.file(appVersion: app)?.format
        }
        var one = SampleLibrary.anyFile, two = SampleLibrary.anyFile, later = SampleLibrary.anyFile
        one["format"] = 1
        two["format"] = 2
        later["format"] = UniverseManifest.currentFormat + 1
        XCTAssertEqual(try pick([one, two, later]), 2)
        two["lowestApp"] = "2.1"
        XCTAssertEqual(try pick([one, two, later]), 1)
        XCTAssertEqual(try pick([one, two, later], app: "2.10"), 2)
        XCTAssertNil(try pick([later]))
        XCTAssertTrue(AppVersion.isAtLeast("2.0", "2"))
        XCTAssertFalse(AppVersion.isAtLeast("2.0", "2.0.1"))
        XCTAssertFalse(AppVersion.isAtLeast("", "1"))
        XCTAssertFalse(AppVersion.isAtLeast("2.0", "soon"))
    }

    func testAPlaceholderIsNoAddress() throws {
        for s in [nil, "", "$(LIBRARY_ADDRESS)", "https://example.com/library", "http://play.vale-maker.com/library"] {
            XCTAssertNil(LibraryAddress(configured: s), s ?? "none")
        }
        let a = try XCTUnwrap(LibraryAddress(configured: "https://play.vale-maker.com/library/"))
        XCTAssertEqual(a.list.absoluteString, "https://play.vale-maker.com/library/v1/list.json")
        XCTAssertEqual(a.piece("ab").absoluteString, "https://play.vale-maker.com/library/v1/p/ab")
        XCTAssertEqual(a.cover("ab").absoluteString, "https://play.vale-maker.com/library/v1/c/ab.jpg")
    }

    func testARequestSaysNothingAboutThePlayer() {
        let r = WebCatalogSite.request(URL(string: "https://play.vale-maker.com/v1/list.json")!, etag: "\"7\"")
        XCTAssertEqual(r.allHTTPHeaderFields, ["Accept-Language": "*", "User-Agent": "AdventureTogether", "If-None-Match": "\"7\""])
    }
}
