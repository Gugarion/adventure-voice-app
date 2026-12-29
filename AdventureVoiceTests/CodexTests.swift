import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The Codex lists only what this reader may see: the host's own view, or a joined phone's cards. Every name here
/// is made up.
final class CodexTests: XCTestCase {
    static let planted = "PLANTED-CODEX-TEXT"
    static let hiddenName = "Cave of PLANTED-CODEX-NAME"

    /// A world with a secret on every kind of hiding place: an entry's DM-only text, another character's version,
    /// an entry nobody knows (its name too), one only another character knows, and a design.
    private func world() -> World {
        var w = World()
        w.entries = [
            WorldEntry(id: "bell", kind: .item, name: "The bell", aliases: ["Old Tom"], known: "It rang at dawn.",
                       secret: Self.planted, revealed: true),
            WorldEntry(id: "ford", kind: .place, name: "The ford", known: "A shallow crossing.", revealed: true,
                       knownBy: [WorldEntry.Knowing(character: "kit", version: "Kit thinks \(Self.planted)"),
                                 WorldEntry.Knowing(character: "mira")]),
            WorldEntry(id: "cave", kind: .place, name: Self.hiddenName, known: "A dark hollow.", secret: Self.planted),
            WorldEntry(id: "vow", kind: .event, name: "The vow", known: "Sworn at the ford.", secret: Self.planted,
                       revealed: true, knownBy: [WorldEntry.Knowing(character: "kit", version: Self.planted)]),
            WorldEntry(id: "kit", kind: .person, name: "Kit", known: "A ferryman.", common: true),
            WorldEntry(id: "lark-arms", kind: .design, name: "Lark arms", known: Self.planted, common: true,
                       look: Self.planted),
        ]
        return w
    }

    /// The visual guide: a character with no world entry, a look that would name the hidden cave, a vehicle.
    private let guide = [
        VisualEntry(key: "mira", kind: "character", name: "Mira", look: PLANTED_LOOK),
        VisualEntry(key: "kit", kind: "character", name: "Kit", look: "short"),
        VisualEntry(key: "cave", kind: "place", name: CodexTests.hiddenName, look: "dark"),
        VisualEntry(key: "boat", kind: "vehicle", name: "The Skiff", look: "small"),
    ]

    /// The host's lists, as CodexView builds them (StorySoFarSession.codex), for a host playing Mira.
    private func host(spoilers: Set<String> = []) -> Codex.Contents {
        let w = world()
        let seen = WorldRules.view(w, for: .host(character: "mira", spoilers: spoilers), openWorld: false)
            .filter { $0.kind != .design }
        let ids = Set(seen.map(\.id))
        let unseen = w.entries.filter { $0.kind != .design && !ids.contains($0.id) }
        return Codex.host(seen: seen, cards: WorldWire.cards(w, for: .player(character: "mira"), openWorld: false),
                          world: w, hidden: unseen.filter { !$0.isRetired }, unlocked: spoilers, guide: guide,
                          unseen: unseen)
    }

    /// A row says "Dead" or "Gone" only as far as this reader knows.
    func testARowSaysWhoIsDead() {
        let seen = [WorldRules.Seen(id: "ysolde", kind: .person, name: "Ysolde", text: "", secret: nil, claim: false, status: .dead, links: []),
                    WorldRules.Seen(id: "kit", kind: .person, name: "Kit", text: "", secret: nil, claim: false, status: .active, links: [])]
        let c = Codex.host(seen: seen, cards: [], world: World(), hidden: [], unlocked: [], guide: [], unseen: [],
                           ties: NameTies.known(seen))
        XCTAssertEqual(c.names.first { $0.id == "ysolde" }?.status, "Dead")
        XCTAssertNil(c.names.first { $0.id == "kit" }?.status)
        let joined = Codex.guest(cards: [WorldCard(id: "mill", kind: "place", name: "The Mill", text: "", status: "gone"),
                                         WorldCard(id: "kit", kind: "person", name: "Kit", text: "", status: "active")])
        XCTAssertEqual(joined.names.first { $0.id == "mill" }?.status, "Gone")
        XCTAssertNil(joined.names.first { $0.id == "kit" }?.status)
    }

    /// A retired entry the host never saw: not listed as hidden, and its look never shows either.
    func testARetiredEntrysLookStaysHidden() {
        var w = world()
        var gone = WorldEntry(id: "tower", kind: .place, name: "Old tower", known: "Fallen.")
        gone.status = .retired
        w.entries.append(gone)
        let seen = WorldRules.view(w, for: .host(character: "mira", spoilers: []), openWorld: false)
            .filter { $0.kind != .design }
        let ids = Set(seen.map(\.id))
        let unseen = w.entries.filter { $0.kind != .design && !ids.contains($0.id) }
        let g = guide + [VisualEntry(key: "tower", kind: "place", name: "Old tower", look: "tall")]
        let c = Codex.host(seen: seen, cards: [], world: w, hidden: unseen.filter { !$0.isRetired },
                           unlocked: [], guide: g, unseen: unseen)
        XCTAssertFalse(c.names.contains { $0.name == "Old tower" })
        XCTAssertFalse(c.hidden.contains { $0.id == "tower" })
        XCTAssertFalse(Codex.visibleLooks(g, hidden: unseen).contains { $0.key == "tower" })
    }

    private func text(_ c: Codex.Contents) -> String {
        (c.names.flatMap { [$0.name, $0.about] + $0.aliases } + c.hidden.map(\.name)).joined(separator: "\n")
    }

    func testNoListShowsASecret() {
        let lists = [host(), host(spoilers: ["cave", "vow"]),
                     Codex.guest(cards: WorldWire.cards(world(), for: .player(character: "mira"), openWorld: false)),
                     Codex.guest(cards: WorldWire.cards(world(), for: .player(character: "mira"), openWorld: true)),
                     Codex.guest(cards: WorldWire.cards(world(), for: .table, openWorld: false))]
        for (i, list) in lists.enumerated() {
            XCTAssertFalse(text(list).contains(Self.planted), "list \(i) showed a secret: \(text(list))")
            XCTAssertFalse(text(list).contains(PLANTED_LOOK), "list \(i) showed a look")
            XCTAssertFalse(text(list).contains("Lark arms"), "list \(i) listed a design")
        }
        // The hidden cave isn't named, not even by its look in the guide.
        XCTAssertFalse(text(host()).contains("PLANTED-CODEX-NAME"))
    }

    func testTheHostsShelves() {
        let c = host()
        XCTAssertEqual(c.shelves.map(\.shelf), [.people, .places, .things])
        XCTAssertEqual(c.shelves[0].items.map(\.name), ["Kit", "Mira"])
        XCTAssertEqual(c.shelves[0].items[1].id, "guide:mira", "Mira has a look but no world entry: her look's page")
        XCTAssertEqual(c.shelves[1].items.map(\.name), ["The ford"])
        XCTAssertEqual(c.shelves[2].items.map(\.name), ["The bell", "The Skiff"], "a vehicle's look is a thing")
        XCTAssertEqual(c.shelves[2].items.first?.aliases, ["Old Tom"])
        // The cave is hidden and never shown, so only that it's there; the vow was shown to the table, so its name.
        XCTAssertEqual(c.hidden.map(\.name).sorted(), [Codex.hiddenName, "The vow"])
    }

    /// A look the DM wrote for an entry hidden from the host never shows: by the entry's id or by its names.
    func testALookOfAHiddenEntryNeverShows() {
        let g = guide + [VisualEntry(key: "shrine", kind: "place", name: "Ford shrine", look: Self.planted)]
        var w = world()
        w.entries.append(WorldEntry(id: "vow2", kind: .place, name: "The far shrine", aliases: ["Ford shrine"],
                                    known: "", secret: Self.planted))
        let hidden = w.entries.filter { ["cave", "vow2"].contains($0.id) }
        let looks = Codex.visibleLooks(g, hidden: hidden).map(\.key)
        XCTAssertFalse(looks.contains("cave"), "hidden by id")
        XCTAssertFalse(looks.contains("shrine"), "hidden by another name")
        XCTAssertTrue(looks.contains("mira"))
    }

    func testARevealedEntryOpensOnTheHostsPhoneOnly() {
        let c = host(spoilers: ["cave"])
        let cave = c.names.first { $0.id == "cave" }
        XCTAssertEqual(cave?.about, "A dark hollow.")
        XCTAssertEqual(cave?.unlocked, true)
        XCTAssertFalse(c.hidden.contains { $0.id == "cave" })
    }

    func testAJoinedPhoneSeesItsOwnVersion() {
        let kit = Codex.guest(cards: WorldWire.cards(world(), for: .player(character: "kit"), openWorld: false))
        XCTAssertEqual(kit.names.first { $0.id == "ford" }?.about, "Kit thinks \(Self.planted)")
        XCTAssertEqual(kit.shelves.first { $0.shelf == .events }?.items.first?.name, "The vow")
        XCTAssertTrue(kit.hidden.isEmpty, "a joined phone never hears what's hidden from it")
    }

    func testCharactersAndPlacesNeverNameAHiddenEntry() {
        var g = guide
        for i in g.indices { g[i].referenceImage = "\(g[i].key).png" }
        g.append(VisualEntry(key: "vow", kind: "place", name: "Ford shrine", look: "", referenceImage: "vow.png"))
        let hidden = world().entries.filter { ["cave", "vow"].contains($0.id) }
        XCTAssertEqual(Codex.sheets(guide: g, hidden: hidden).map(\.name), ["Kit", "Mira"])
    }

    func testAPlateOfAHiddenEntryNeverShows() {
        func plated(_ key: String, _ name: String) -> VisualEntry {
            var e = VisualEntry(key: key, kind: KindRules.kind, name: name, look: "grey hide")
            e.plates = [Plate(id: "pl-" + key, role: .turnaround, file: "plate-\(key).png", lookHash: PlateRules.lookHash("grey hide"),
                              engine: PlateRules.pcEngine, kept: Date())]
            return e
        }
        let g = [plated("vow", "Ford shrine"), plated("beast", "Marsh beast")]
        let hidden = world().entries.filter { $0.id == "vow" }
        XCTAssertEqual(Codex.plates(guide: g, hidden: hidden).map(\.plate.file), ["plate-beast.png"])
        var stale = g[1]
        stale.reword("brown hide")
        XCTAssertTrue(Codex.plates(guide: [stale], hidden: []).isEmpty, "a plate of an older look isn't shown")
    }

    func testFind() {
        let c = host()
        XCTAssertEqual(Codex.find("tom", in: c).names.map(\.id), ["bell"])
        XCTAssertEqual(Codex.find("shallow", in: c).names.map(\.id), ["ford"])
        XCTAssertEqual(Codex.find("vow", in: c).hidden.map(\.id), ["vow"])
        XCTAssertTrue(Codex.find("hidden", in: c).isEmpty, "\"Hidden entry\" is not a name")
        XCTAssertTrue(Codex.find("PLANTED", in: c).isEmpty)
        XCTAssertEqual(Codex.find("  ", in: c), c)
    }

    /// The Story so far page goes over the wire built, never as the notes: no vault, no other section.
    func testTheStorySoFarTravelsWithoutTheNotes() throws {
        let notes = "## Premise\nA road.\n## Cast\nKit \(Self.planted)\n## Open threads\n- The bell.\n## DM Vault\n\(Self.planted)"
        var s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 2, entries: [], live: "", busy: false,
                           seats: [], mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        s.storySoFar = StorySoFar.page(notes: notes)
        let data = try XCTUnwrap(TableWire.encode(.state(s)))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(Self.planted))
        guard case .state(let back)? = TableWire.decode(data) else { return XCTFail("not read back") }
        XCTAssertEqual(back.storySoFar?.about, ["A road."])
        XCTAssertEqual(back.storySoFar?.threads, ["The bell."])
    }
}

private let PLANTED_LOOK = "PLANTED-CODEX-LOOK"
