import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What of the world leaves the host's phone, for whom, and how it travels. Every name here is made up.
final class WorldWireTests: XCTestCase {
    static let secret = "PLANTED-SECRET-TEXT"
    static let otherVersion = "PLANTED-OTHER-VERSION"
    static let hiddenName = "PLANTED-HIDDEN-NAME"
    static let hiddenText = "PLANTED-HIDDEN-TEXT"
    static let lookText = "PLANTED-LOOK"
    static let spoiled = "PLANTED-SPOILER-UNLOCK"

    /// A world with something in it that no player may read: a secret, another character's version, an entry
    /// nobody has learned, a design's look, a known-by list.
    private func world() -> World {
        var w = World()
        w.entries = [
            WorldEntry(id: "coast", kind: .land, name: "Stormcoast", known: "A windy coast.", common: true,
                       links: [WorldLink(rel: .wears, to: "coast-cloth")]),
            WorldEntry(id: "house-wren", kind: .house, name: "House Wren", aliases: ["the Wrens"], known: "Boat builders.",
                       secret: Self.secret, revealed: true,
                       links: [WorldLink(rel: .partOf, to: "coast"), WorldLink(rel: .swornTo, to: "hidden-king"),
                               WorldLink(rel: .flies, to: "wren-emblem")]),
            WorldEntry(id: "old-queen", kind: .ruler, name: "Queen Ysolde", known: "Died of fever.",
                       knownBy: [WorldEntry.Knowing(character: "mira", version: "Poisoned, she believes."),
                                 WorldEntry.Knowing(character: "kit", version: Self.otherVersion)],
                       status: .dead, tier: .claim),
            WorldEntry(id: "hidden-king", kind: .ruler, name: Self.hiddenName, known: Self.hiddenText, secret: Self.secret,
                       links: [WorldLink(rel: .rules, to: "coast")]),
            WorldEntry(id: "wren-emblem", kind: .design, name: "Wren emblem", look: Self.lookText, form: "emblem"),
            WorldEntry(id: "coast-cloth", kind: .design, name: "Coast cloth", look: Self.lookText, form: "clothing"),
            WorldEntry(id: "burned-mill", kind: .place, name: "The burned mill", known: "Gone.", revealed: true,
                       status: .retired, retiredBecause: Self.secret),
        ]
        return w
    }

    private func payload(_ cards: [WorldCard]) throws -> String {
        let s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 1, entries: [], live: "", busy: false,
                           seats: [], mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        var state = s
        state.world = WorldUpdate(full: true, cards: cards)
        return String(decoding: try XCTUnwrap(TableWire.encode(.state(state))), as: UTF8.self)
    }

    private func assertNothingPlanted(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for planted in [Self.secret, Self.otherVersion, Self.hiddenName, Self.hiddenText, Self.lookText, Self.spoiled,
                        "knownBy", "\"tier\"", "\"source\"", "\"secret\"", "\"look\"", "hidden-king", "burned-mill"] {
            XCTAssertFalse(text.contains(planted), "\(planted) reached the payload", file: file, line: line)
        }
    }

    // MARK: The filter

    func testAPlayerGetsTheirOwnViewAndNothingElse() throws {
        let cards = WorldWire.cards(world(), for: .player(character: "mira"), openWorld: false)
        XCTAssertEqual(Set(cards.map(\.id)), ["coast", "house-wren", "old-queen"])
        XCTAssertEqual(cards.first { $0.id == "old-queen" }?.text, "Poisoned, she believes.")
        XCTAssertEqual(cards.first { $0.id == "old-queen" }?.status, "dead")
        XCTAssertEqual(cards.first { $0.id == "old-queen" }?.claim, true)
        XCTAssertEqual(cards.first { $0.id == "house-wren" }?.aliases, ["the Wrens"])
        // Links only to cards this player has: not to the hidden king, not to a design.
        XCTAssertEqual(cards.first { $0.id == "house-wren" }?.links, [WorldCard.Link(rel: "part of", to: "coast")])
        XCTAssertNil(cards.first { $0.id == "coast" }?.links)
        try assertNothingPlanted(payload(cards))
    }

    func testAnotherCharacterNeverGetsMirasVersion() throws {
        let kit = WorldWire.cards(world(), for: .player(character: "kit"), openWorld: false)
        XCTAssertEqual(kit.first { $0.id == "old-queen" }?.text, Self.otherVersion)
        let sam = WorldWire.cards(world(), for: .player(character: "sam"), openWorld: false)
        XCTAssertNil(sam.first { $0.id == "old-queen" })
        XCTAssertFalse(try payload(sam).contains("Poisoned"))
    }

    func testOpenWorldShowsKnownTextButNoSecretsOrOtherVersions() throws {
        let cards = WorldWire.cards(world(), for: .player(character: "sam"), openWorld: true)
        XCTAssertEqual(Set(cards.map(\.id)), ["coast", "house-wren", "old-queen", "hidden-king"])
        XCTAssertEqual(cards.first { $0.id == "old-queen" }?.text, "Died of fever.")
        let text = try payload(cards)
        XCTAssertFalse(text.contains(Self.secret))
        XCTAssertFalse(text.contains(Self.otherVersion))
        XCTAssertFalse(text.contains(Self.lookText))
        XCTAssertFalse(text.contains("knownBy"))
    }

    func testTheTableAndADisplayGetOnlyWhatEveryoneKnows() throws {
        let cards = WorldWire.cards(world(), for: .table, openWorld: false)
        XCTAssertEqual(Set(cards.map(\.id)), ["coast", "house-wren"])
        XCTAssertFalse(try payload(cards).contains("Poisoned"))
        try assertNothingPlanted(payload(cards))
    }

    func testAPlayerWithoutACharacterReadsWhatTheTableKnows() {
        XCTAssertEqual(WorldWire.reader(for: PartyPlayer(name: "Sam")), .table)
        XCTAssertEqual(WorldWire.reader(for: PartyPlayer(name: "Sam", character: "Mira Fen")), .player(character: "mira-fen"))
        XCTAssertEqual(WorldWire.reader(for: PartyPlayer(name: "Sam", character: "Mira Fen", characterKey: "Mira")), .player(character: "mira"))
        XCTAssertEqual(WorldWire.reader(for: nil), .table)
    }

    func testPicturesComeFromTheEntryOrTheGuide() {
        var w = world()
        w.entries[1].picture = "lore-1.png"
        let cards = WorldWire.cards(w, for: .table, openWorld: false, pictures: ["coast": "sheet-coast.png", "house-wren": "sheet.png"])
        XCTAssertEqual(cards.first { $0.id == "house-wren" }?.picture, "lore-1.png")
        XCTAssertEqual(cards.first { $0.id == "coast" }?.picture, "sheet-coast.png")
    }

    // MARK: A shared screen

    func testADisplayStateCarriesNothingPrivate() throws {
        var you = PartyPlayer(name: "Sam", character: "Mira")
        you.inbox = [PrivateBeat(text: Self.secret)]
        var s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 2,
                           entries: [TableEntry(id: 1, dm: true, text: "The gate opens.", options: [TableOption(letter: "A", text: "Go in")],
                                                fate: .successAtCost)],
                           live: "", busy: false, seats: [], mode: .narrative, spotlight: nil, reaction: nil,
                           you: you, yourMove: Self.secret, skipVote: nil)
        s.rejoinToken = Self.secret
        s.storySoFar = StorySoFar.Page(about: [Self.secret])
        s.confessions = [Self.secret]
        s.interview = [InterviewLine(dm: false, text: Self.secret)]
        s.corrections = [Self.secret]
        s.world = WorldUpdate(full: true, cards: WorldWire.cards(world(), for: .player(character: "mira"), openWorld: false))
        let tableCards = WorldWire.cards(world(), for: .table, openWorld: false)
        let d = TableWire.forDisplay(s, world: WorldUpdate(full: true, cards: tableCards))
        XCTAssertEqual(d.display, true)
        XCTAssertNil(d.screenPlaysSound, "the screen plays the sound only when the host chooses it")
        XCTAssertEqual(d.entries.first?.options.count, 1)          // the options and the story stay
        XCTAssertEqual(d.entries.first?.fate, .successAtCost)
        let text = String(decoding: try XCTUnwrap(TableWire.encode(.state(d))), as: UTF8.self)
        XCTAssertFalse(text.contains(Self.secret))
        XCTAssertFalse(text.contains("Poisoned"))                   // no player's own world view
        assertNothingPlanted(text)
    }

    func testDisplayAndCorrectAndFateTravel() throws {
        for m: TableMessage in [.display, .correct("Kit has the lantern")] {
            let data = try XCTUnwrap(TableWire.encode(m))
            XCTAssertNotNil(TableWire.decode(data))
        }
        XCTAssertNil(TableMove(.display))                           // a screen makes no moves
        let entry = TableEntry(id: 3, dm: true, text: "It holds.", fate: .setback)
        let back = try JSONDecoder().decode(TableEntry.self, from: JSONEncoder().encode(entry))
        XCTAssertEqual(back.fate, .setback)
    }

    // MARK: Updates

    func testUpdatesSendOnlyChangesAndRemovals() {
        var w = world()
        let first = WorldWire.cards(w, for: .player(character: "mira"), openWorld: false)
        let (u1, sent1) = WorldWire.update(first, since: nil)
        XCTAssertEqual(u1?.full, true)
        XCTAssertEqual(u1?.cards.count, 3)
        var phone = WorldWire.merge(u1!, into: [])

        // Nothing changed: nothing goes.
        let (u2, sent2) = WorldWire.update(first, since: sent1)
        XCTAssertNil(u2)

        // One entry changes, one leaves this player's view.
        w.entries[0].known = "A windy coast of horse lords."
        w.entries[2].knownBy = []
        let next = WorldWire.cards(w, for: .player(character: "mira"), openWorld: false)
        let (u3, _) = WorldWire.update(next, since: sent2)
        XCTAssertEqual(u3?.full, false)
        XCTAssertEqual(u3?.cards.map(\.id), ["coast"])
        XCTAssertEqual(u3?.removed, ["old-queen"])
        phone = WorldWire.merge(u3!, into: phone)
        XCTAssertEqual(Set(phone.map(\.id)), Set(next.map(\.id)))
        XCTAssertEqual(phone.first { $0.id == "coast" }?.text, "A windy coast of horse lords.")
    }

    func testRevisionsAreStableAndFollowEveryShownField() {
        let a = WorldCard(id: "x", kind: "place", name: "The Ford", text: "Shallow.")
        XCTAssertEqual(WorldWire.revision(of: a), WorldWire.revision(of: a))
        var b = a; b.text = "Deep."
        var c = a; c.claim = true
        var d = a; d.links = [WorldCard.Link(rel: "part of", to: "y")]
        XCTAssertEqual(Set([a, b, c, d].map(WorldWire.revision)).count, 4)
    }

    func testACardOfANewerKindStillReads() throws {
        let json = #"{"id":"x","kind":"starship","name":"The Kestrel","text":"Fast.","status":"lost","rev":1}"#
        let c = try JSONDecoder().decode(WorldCard.self, from: Data(json.utf8))
        XCTAssertEqual(c.entryKind, .custom)
        XCTAssertEqual(c.name, "The Kestrel")
    }

    // MARK: Table rules on the wire

    func testTableRulesTravelWithOpenWorld() throws {
        var r = TableRules()
        r.set("tone", to: 3)
        r.openWorld = true
        var s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 1, entries: [], live: "", busy: false,
                           seats: [], mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        s.tableRules = r
        guard case .state(let back)? = TableWire.decode(try XCTUnwrap(TableWire.encode(.state(s)))) else { return XCTFail() }
        XCTAssertEqual(back.tableRules?.stops, r.stops)
        XCTAssertTrue(back.tableRules?.isOpenWorld ?? false)
        // Rules saved before Open world existed still read, with it off.
        let old = try JSONDecoder().decode(TableRules.self, from: Data(#"{"stops":{"tone":1},"notes":{},"updated":0}"#.utf8))
        XCTAssertFalse(old.isOpenWorld)
        XCTAssertFalse(r.forDM.contains("Open world"))              // the DM's note is unchanged by it
    }

    func testTheVersionWentUpOnce() {
        XCTAssertEqual(TableWire.version, 13)
    }

    // MARK: What the DM reads

    func testTheDMsWorldHasEverythingForTheDMAndNothingForAnEmptyWorld() throws {
        let b = ContextBuilder()
        XCTAssertEqual(b.frozenWorld(World(), party: [], chapter: 1), "")
        let d = b.frozenWorld(world(), party: [], chapter: 1)
        XCTAssertTrue(d.contains(Self.secret))
        XCTAssertTrue(d.contains("mira (believes: Poisoned, she believes.)"))
        XCTAssertTrue(d.contains("hidden-king"))
        XCTAssertFalse(d.contains("burned-mill"))                    // retired
        var big = World()
        big.entries = (0..<400).map { WorldEntry(id: "e\($0)", kind: .place, name: "Place \($0)", known: String(repeating: "x", count: 100)) }
        let capped = b.frozenWorld(big, party: [], chapter: 1)
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(capped), b.budget.digest + b.budget.index + 10)
        XCTAssertTrue(capped.contains(ContextBuilder.indexHead))
    }
}
