import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What the world record gives away, and to whom: a marker word in each hidden field, looked for in everything
/// each reader gets. Names are made up.
final class LeakTests: XCTestCase {
    private func world() -> World {
        World(entries: [
            WorldEntry(id: "mask", kind: .person, name: "The Mask", aliases: ["Grey Face"], known: "A masked rider.",
                       secret: "SECRETWORD", revealed: true,
                       knownBy: [WorldEntry.Knowing(character: "kit", version: "KITVERSION", names: ["TRUENAME"])],
                       links: [WorldLink(rel: .serves, to: "crown", knownBy: ["kit"]), WorldLink(rel: .enemyOf, to: "bram")],
                       status: .dead, audience: .all, seenStatus: .active),
            WorldEntry(id: "crown", kind: .faction, name: "The Crown", known: "They rule.", common: true),
            WorldEntry(id: "bram", kind: .person, name: "Bram", known: "A smith.", revealed: true),
            WorldEntry(id: "cellar", kind: .place, name: "HIDDENPLACE", known: "HIDDENTEXT"),
        ])
    }

    private func text(_ w: World, _ r: WorldWire.Reader, open: Bool = false) throws -> String {
        String(decoding: try JSONEncoder().encode(WorldWire.cards(w, for: r, openWorld: open)), as: UTF8.self)
    }

    func testEachReaderGetsOnlyTheirPart() throws {
        let w = world()
        for reader in [WorldWire.Reader.player(character: "mira"), .table] {
            let t = try text(w, reader)
            for marker in ["SECRETWORD", "KITVERSION", "TRUENAME", "HIDDENPLACE", "HIDDENTEXT", "dead", "serves"] {
                XCTAssertFalse(t.contains(marker), "\(reader) reads \(marker)")
            }
            XCTAssertTrue(t.contains("A masked rider."), "one character's own version doesn't hide it from the rest")
            XCTAssertTrue(t.contains("enemy of"))
        }
        let kit = try text(w, .player(character: "kit"))
        for own in ["KITVERSION", "TRUENAME", "dead", "serves"] { XCTAssertTrue(kit.contains(own), own) }
        for marker in ["SECRETWORD", "HIDDENPLACE", "HIDDENTEXT"] { XCTAssertFalse(kit.contains(marker), marker) }
    }

    func testAnOpenWorldStillKeepsSecretsAndPrivateParts() throws {
        let t = try text(world(), .player(character: "mira"), open: true)
        for marker in ["SECRETWORD", "KITVERSION", "TRUENAME", "dead", "serves"] { XCTAssertFalse(t.contains(marker), marker) }
    }

    func testTheHostSeesTheTruthOnlyOfWhatTheyUnlocked() {
        let locked = WorldRules.view(world(), for: .host(character: "mira", spoilers: [])).first { $0.id == "mask" }
        XCTAssertEqual(locked?.status, .active)
        XCTAssertNil(locked?.secret)
        XCTAssertEqual(locked?.aliases, ["Grey Face"])
        let open = WorldRules.view(world(), for: .host(character: "mira", spoilers: ["mask"])).first { $0.id == "mask" }
        XCTAssertEqual(open?.status, .dead)
        XCTAssertEqual(open?.secret, "SECRETWORD")
        XCTAssertEqual(open?.aliases, ["Grey Face", "TRUENAME"])
        XCTAssertEqual(open?.links.count, 2)
    }

    func testAnOlderStoryReadsAsBefore() throws {
        // Shown, with a known-by list and nothing said about the audience: the list alone, as it always was.
        let old = #"{"id":"vow","kind":"event","name":"The vow","aliases":[],"known":"A promise.","common":false,"revealed":true,"knownBy":[{"character":"kit"}],"links":[{"rel":"located in","to":"ford"}],"status":"active","tier":"canon","source":"dm","firstChapter":1,"lastChapter":1}"#
        let e = try JSONDecoder().decode(WorldEntry.self, from: Data(old.utf8))
        XCTAssertFalse(WorldRules.knows("mira", e))
        XCTAssertTrue(WorldRules.knows("kit", e))
        XCTAssertFalse(e.links[0].isPrivate)
    }

    func testAPrivateVersionLaterKeepsTheEntryOpen() {
        var w = World(entries: [WorldEntry(id: "bram", kind: .person, name: "Bram", known: "A smith.", revealed: true)])
        w = WorldRules.apply([.init(id: "bram", knownBy: [.init(character: "kit", version: "A spy.")])], to: w, by: .dm, chapter: 1).world
        XCTAssertEqual(WorldRules.text(of: w.entries[0], for: "mira", openWorld: false), "A smith.")
        XCTAssertEqual(WorldRules.text(of: w.entries[0], for: "kit", openWorld: false), "A spy.")
        w = WorldRules.apply([.init(id: "bram", revealed: false)], to: w, by: .dm, chapter: 1).world
        XCTAssertNil(WorldRules.text(of: w.entries[0], for: "mira", openWorld: false))
    }

    func testTheTruthComesOut() {
        var w = world()
        w = WorldRules.apply([.init(id: "mask", addLinks: [WorldLink(rel: .serves, to: "crown", knownBy: [])], seenStatus: .dead)],
                             to: w, by: .dm, chapter: 2).world
        XCTAssertNil(w.entries[0].seenStatus)
        let seen = WorldRules.view(w, for: .player(character: "mira")).first { $0.id == "mask" }
        XCTAssertEqual(seen?.status, .dead)
        XCTAssertEqual(seen?.links.count, 2)
        XCTAssertEqual(w.entries[0].links.count, 2, "the same link, not a second one")
    }

    func testTheDMReadsWhoKnowsWhat() {
        let w = world()
        let t = ContextBuilder.entryText(w.entries[0], in: w)
        for part in ["dead; those not in Known by think: active", "The whole table knows it", "TRUENAME", "only kit know"] {
            XCTAssertTrue(t.contains(part), "\(part) in \(t)")
        }
        XCTAssertEqual(WorldRules.named(in: "Is truename here?", world: w).map(\.id), ["mask"])
    }

    func testAUniversesOpenPartHoldsNoneOfIt() throws {
        let s = UniverseRules.split(world(), mode: .sealed, changed: ["mask": .keepAsNow])
        let open = String(decoding: try JSONEncoder().encode(s.world), as: UTF8.self)
        for marker in ["SECRETWORD", "KITVERSION", "TRUENAME", "HIDDENPLACE", "HIDDENTEXT", "dead", "serves"] {
            XCTAssertFalse(open.contains(marker), marker)
        }
        XCTAssertTrue(s.sealed.contains { $0.id == "mask" && $0.status == .dead })
        XCTAssertTrue(UniverseRules.changedInPlay(world(), base: nil).named.isEmpty, "a death the table hasn't heard of isn't named")
    }
}
