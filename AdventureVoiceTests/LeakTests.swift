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
                       knownBy: [WorldEntry.Knowing(character: "kit", version: "KITVERSION", names: ["TRUENAME"], status: .dead)],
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

    /// A name's page reads its ties from the reader's own list: a private one shows from neither end, nor does a
    /// status only one character learned, or a name the reader hasn't met.
    func testTiesShowOnlyWhatTheReaderKnows() {
        var w = world()
        w.entries[2].links = [WorldLink(rel: .locatedIn, to: "cellar")]
        func ties(_ viewer: WorldRules.Viewer) -> [NameTies.Known] { NameTies.known(WorldRules.view(w, for: viewer, openWorld: false)) }
        for viewer in [WorldRules.Viewer.player(character: "mira"), .host(character: "mira", spoilers: []), .host(character: nil, spoilers: [])] {
            let list = ties(viewer)
            XCTAssertEqual(NameTies.groups(for: "mask", in: list).map(\.label), ["Enemies"], "\(viewer)")
            XCTAssertEqual(NameTies.groups(for: "crown", in: list), [], "nor from the other end")
            XCTAssertEqual(NameTies.groups(for: "bram", in: list).flatMap(\.names).map(\.id), ["mask"], "nothing about the cellar")
            XCTAssertNil(NameTies.status(of: "mask", in: list))
        }
        let kit = ties(.player(character: "kit"))
        XCTAssertEqual(NameTies.groups(for: "mask", in: kit).map(\.label), ["Serves", "Enemies"])
        XCTAssertEqual(NameTies.groups(for: "crown", in: kit).flatMap(\.names).map(\.id), ["mask"])
        XCTAssertEqual(NameTies.status(of: "mask", in: kit), "Dead")
        // A joined phone reads the same from its cards.
        let cards = NameTies.known(WorldWire.cards(w, for: .player(character: "mira"), openWorld: false))
        XCTAssertEqual(NameTies.groups(for: "mask", in: cards).map(\.label), ["Enemies"])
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

    func testAWrongVersionDoesNotShowTheTrueStatus() {
        var w = world()
        w.entries[0].knownBy.append(.init(character: "mira", version: "They rode north."))
        w.entries[0].knownBy.append(.init(character: "sam"))
        func status(_ c: String) -> WorldEntry.Status? { WorldRules.view(w, for: .player(character: c)).first { $0.id == "mask" }?.status }
        XCTAssertEqual(status("mira"), .active)
        XCTAssertEqual(status("sam"), .dead, "on the list with no version: they know the truth")
        XCTAssertEqual(status("kit"), .dead)
        XCTAssertTrue(ContextBuilder.entryText(w.entries[0], in: w).contains("believes: They rode north.; thinks it is active"))
    }

    func testAPrivateLinkPassesNoLivery() {
        var spy = WorldEntry(id: "spy", kind: .person, name: "Bram", known: "A smith.", revealed: true)
        spy.links = [WorldLink(rel: .serves, to: "crown", knownBy: ["kit"])]
        var crown = WorldEntry(id: "crown", kind: .faction, name: "The Crown", known: "They rule.", common: true)
        crown.links = [WorldLink(rel: .flies, to: "badge")]
        var badge = WorldEntry(id: "badge", kind: .design, name: "Badge")
        badge.look = "a white tower"
        var w = World(entries: [spy, crown, badge])
        XCTAssertTrue(WorldRules.designs(for: "spy", in: w).isEmpty)
        w.entries[0].links[0].knownBy = nil
        XCTAssertEqual(WorldRules.designs(for: "spy", in: w).map(\.design), ["badge"])
    }

    func testALookUnderANameTheReaderLacksIsHidden() {
        let guide = [VisualEntry(key: "mask", kind: "character", name: "The Mask", look: "grey cloak"),
                     VisualEntry(key: "rider", kind: "character", name: "Truename", look: "a scarred face"),
                     VisualEntry(key: "cellar", kind: "place", name: "Hiddenplace", look: "wet stone")]
        func looks(_ c: String) -> [String] {
            let seen = WorldRules.view(world(), for: .player(character: c)), ids = Set(seen.map(\.id))
            return Codex.visibleLooks(guide, hidden: world().entries.filter { !ids.contains($0.id) },
                                      withheld: WorldRules.withheldNames(world(), shown: seen.flatMap { [$0.name] + $0.aliases })).map(\.key)
        }
        XCTAssertEqual(looks("mira"), ["mask"])
        XCTAssertEqual(looks("kit"), ["mask", "rider"])
    }

    func testAWordOfAHiddenNameGivesItAway() {
        let withheld: Set<String> = [WorldRules.fold("Lord Vane")]
        for t in ["Vane", "Lord Vane", "old lord vane"] { XCTAssertTrue(WorldRules.givesAway(t, withheld), t) }
        for t in ["Van", "Bram", ""] { XCTAssertFalse(WorldRules.givesAway(t, withheld), t) }
        XCTAssertFalse(WorldRules.givesAway("Vane", withheld, shown: ["Lady Vane"]), "a word of a name everyone knows")
        XCTAssertTrue(WorldRules.givesAway("Lord Vane", withheld, shown: ["Lady Vane"]))
    }

    func testADesignNamedAfterSomethingHiddenIsHiddenToo() throws {
        let w = World(entries: [WorldEntry(id: "hand", kind: .faction, name: "Crimson Hand", known: "Killers."),
                                WorldEntry(id: "badge", kind: .design, name: "Crimson Hand badge", revealed: true)])
        let badge = VisualEntry(key: "badge", kind: SharedDesignRules.kind, name: "Crimson Hand badge", look: "a red palm")
        XCTAssertTrue(Codex.visibleLooks([badge], hidden: [w.entries[0]]).isEmpty)
        XCTAssertEqual(Codex.visibleLooks([badge], hidden: []).count, 1)
        let s = UniverseRules.split(w, mode: .sealed)
        XCTAssertTrue(s.world.entries.isEmpty)
        XCTAssertEqual(Set(s.sealed.map(\.id)), ["hand", "badge"])
    }

    func testALookUpHidesNothingFromOthersAndGivesWayToTheDM() {
        var e = WorldEntry(id: "bram", kind: .custom, name: "Bram", known: "", knownBy: [.init(character: "kit", version: "The smith you met.")])
        e.source = .keeper
        var w = World(entries: [e])
        let look = VisualEntry(key: "bram", kind: "character", name: "Bram", look: "a smith")
        XCTAssertEqual(Codex.visibleLooks([look], hidden: w.entries, withheld: WorldRules.withheldNames(w, shown: [])).count, 1)
        XCTAssertFalse(UniverseLibrary.Hidden(w).holds(key: "bram", name: "Bram"))
        XCTAssertNil(WorldRules.text(of: w.entries[0], for: "mira", openWorld: true))
        w = WorldRules.apply([.init(id: "bram", known: "The king's brother.", revealed: true)], to: w, by: .dm, chapter: 1).world
        for c in ["kit", "mira"] { XCTAssertEqual(WorldRules.text(of: w.entries[0], for: c, openWorld: false), "The king's brother.", c) }
    }

    func testHavingAskedIsntKnowing() {
        var e = WorldEntry(id: "bram", kind: .custom, name: "Bram", knownBy: [.init(character: "kit", version: "The smith you met.")])
        e.source = .keeper
        // Only Mira learns the truth: Kit, who once looked the name up, keeps the answer they got and nothing more.
        let w = WorldRules.apply([.init(id: "bram", known: "The king's brother.", knownBy: [.init(character: "mira")])],
                                 to: World(entries: [e]), by: .dm, chapter: 1).world
        XCTAssertEqual(WorldRules.text(of: w.entries[0], for: "mira", openWorld: false), "The king's brother.")
        XCTAssertEqual(WorldRules.text(of: w.entries[0], for: "kit", openWorld: false), "The smith you met.")
        // Told to the whole table later, it reads the same for everyone.
        let told = WorldRules.apply([.init(id: "bram", revealed: true)], to: w, by: .dm, chapter: 1).world
        XCTAssertEqual(WorldRules.text(of: told.entries[0], for: "kit", openWorld: false), "The king's brother.")
        XCTAssertTrue(WorldRules.says("I am Ash.", "Ash"))
        XCTAssertFalse(WorldRules.says("Only ashes are left.", "Ash"))
        // With a secret or a private name on it, it's hidden like anything else.
        XCTAssertTrue(e.isLookUp)
        e.secret = "He is the king's brother."
        XCTAssertFalse(e.isLookUp)
        e.secret = nil
        e.knownBy.append(.init(character: "mira", names: ["Truename"]))
        XCTAssertFalse(e.isLookUp)
        XCTAssertTrue(WorldRules.withheldNames(World(entries: [e]), shown: []).contains("truename"))
    }

    func testADesignStaysBehindWithoutWhatItIsNamedAfter() {
        let w = World(entries: [WorldEntry(id: "hand", kind: .faction, name: "Crimson Hand", known: "Killers."),
                                WorldEntry(id: "badge", kind: .design, name: "Crimson Hand badge", revealed: true)])
        XCTAssertTrue(UniverseRules.split(w, mode: .sealed, leaveOut: ["hand"]).sealed.isEmpty)
        let badge = VisualEntry(key: "badge", kind: SharedDesignRules.kind, name: "Crimson Hand badge", look: "a red palm")
        func out(_ sealed: [WorldEntry]) -> [String] {
            UniverseLibrary.exportGuide(VisualGuide(style: "", entries: [badge]), players: [], readyMade: [], pictures: [],
                                        sealed: sealed, hidden: UniverseLibrary.Hidden(w)).secret.map(\.key)
        }
        XCTAssertEqual(out([w.entries[1]]), [])
        XCTAssertEqual(out(w.entries), ["badge"])
        // A reader who knows the name sees the design, whatever entry of that name is still hidden.
        XCTAssertEqual(Codex.visibleLooks([badge], hidden: [w.entries[0]], withheld: []).count, 1)
    }

    func testAPlayersOwnOptionsReplaceTheTablesOnlyOnTheSameTurn() {
        let table = [TableEntry(id: 1, dm: true, text: "Before."), TableEntry(id: 2, dm: true, text: "Now.")]
        var mine = table[1]
        mine.options = [TableOption(letter: "A", text: "Climb")]
        XCTAssertEqual(TableEntry.overlay(mine, on: table), [table[0], mine])
        XCTAssertEqual(TableEntry.overlay(nil, on: table), table)
        mine.id = 3
        XCTAssertEqual(TableEntry.overlay(mine, on: table), table, "a file ahead of the table changes nothing yet")
    }

    func testASecretMoveHasNoLabel() {
        let l = RewindRules.label("[[secret from Sam]] Sam does this in secret: pockets the coin", speaker: "Sam (Mira)")
        XCTAssertEqual(l, RewindRules.neutralLabel)
        XCTAssertEqual(RewindRules.shown("Sam (Mira): [[secret from Sam]] Sam does this"), RewindRules.neutralLabel)
        XCTAssertEqual(RewindRules.shown("Sam (Mira): We wait"), "Sam (Mira): We wait")
    }

    func testAPhoneReadsOnlyItsOwnPlayersOptions() {
        let turn = "{narrator} The door opens.\n{kit|low} Go.\n[[options: kit]]\nA) KITRUN\nB) KITHIDE\n[[options: mira]]\nA) Wait\nB) Climb\n[[scene: a hall | cast: WHOISTHERE\n| shot: wide]]"
        let mira = TurnParser.spoken(turn, keys: ["Mira"])
        for t in ["KITRUN", "KITHIDE", "WHOISTHERE", "shot"] { XCTAssertFalse(mira.contains(t), t) }
        for t in ["{kit|low} Go.", "[[options: mira]]", "B) Climb"] { XCTAssertTrue(mira.contains(t), t) }
        XCTAssertFalse(TurnParser.spoken(turn, keys: []).contains("Climb"))
        XCTAssertEqual(TurnParser.spoken("[[options: kit]]\nA) Run\nB) Hide\n{bram} Hurry.\n[[ shot: wide | scene: a hall ]]", keys: ["mira"]), "{bram} Hurry.",
                       "what everyone sees after the options is read to everyone")
        XCTAssertEqual(TurnParser.spoken("Rain.\nA) Run\nB) Hide\nC) Wait", keys: []), "Rain.\nA) Run\nB) Hide\nC) Wait")
        // Options for the whole table after one player's: read to everyone who sees them, and only to them.
        let both = "Rain.\n[[options: kit]]\nA) KITRUN\nB) KITHIDE\nA) Swim\nB) Float\nC) Dive"
        XCTAssertEqual(TurnParser.spoken(both, keys: ["mira"]), "Rain.\nA) Swim\nB) Float\nC) Dive")
        XCTAssertEqual(TurnParser.spoken(both, keys: ["kit"]), "Rain.\n[[options: kit]]\nA) KITRUN\nB) KITHIDE")
        XCTAssertEqual(TurnParser.parse(both).options(for: ["mira"]).map(\.text), ["Swim", "Float", "Dive"], "as on screen")
        XCTAssertEqual(TurnParser.parse(both).options(for: ["kit"]).map(\.text), ["KITRUN", "KITHIDE"])
    }

    func testAUniversesOpenGuideHoldsNoHiddenLook() {
        var cellar = VisualEntry(key: "cellar", kind: "place", name: "Hiddenplace", look: "wet stone")
        cellar.referenceImage = "cellar.png"
        let guide = VisualGuide(style: "", entries: [VisualEntry(key: "bram", kind: "character", name: "Bram", look: "a smith"), cellar,
                                                     VisualEntry(key: "rider", kind: "character", name: "Truename", look: "a scar")])
        let hidden = UniverseLibrary.Hidden(world())
        let out = UniverseLibrary.exportGuide(guide, players: [], readyMade: [], pictures: Set(UniverseManifest.PictureGroup.allCases),
                                              sealed: world().entries, hidden: hidden)
        XCTAssertEqual(out.guide.entries.map(\.key), ["bram"])
        XCTAssertEqual(out.secret.map(\.key), ["cellar", "rider"])
        XCTAssertNil(out.secret[0].referenceImage)
        XCTAssertFalse(out.files.contains("cellar.png"))
        XCTAssertTrue(out.leftOut.isEmpty, "the host isn't told of it either")
        // Its entry isn't in the file (dead in play, say): nothing would hide the look in the new story, so it stays behind.
        let alone = UniverseLibrary.exportGuide(guide, players: [], readyMade: [], pictures: [], sealed: [], hidden: hidden)
        XCTAssertEqual(alone.guide.entries.map(\.key), ["bram"])
        XCTAssertTrue(alone.secret.isEmpty)
        // A player's character shared on purpose goes, whether or not the record calls it shown.
        let own = UniverseLibrary.exportGuide(guide, players: ["cellar"], readyMade: ["cellar"], pictures: [], hidden: hidden)
        XCTAssertTrue(own.guide.entries.contains { $0.key == "cellar" })
    }
    // MARK: Chapter pages

    func testAChapterPageHoldsOnlyWhatThePlayersRead() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("leaks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StoryStore(root: folder.appendingPathComponent("Stories"))
        var s = store.createStory(title: "The Mill Road", bible: """
            # The Mill Road

            Kit walks the road.

            ## Chapter log
            ### Chapter 1
            - Kit leaves the mill.

            ## DM Vault
            ### Chapter 1
            - VAULTWORD runs the mill.
            """)
        s.chapter = 2
        store.save(s)
        let turn = """
            The mill burns. {mask}\u{201C}Run,\u{201D}{narrator} says the rider.

            [[options: kit]]
            A) KITONLY
            B) Hide
            C) Shout

            A) Run
            B) Hide
            C) Shout

            [[scene: SCENEWORD at the mill | cast: mask, CASTWORD | place: HIDDENPLACE]]
            """
        store.saveMessages([.table("Begin Chapter 1"), DMMessage(.dm, [.text(turn)]),
                            .table("[[secret from Ana]] Kit does this in secret: SECRETMOVE"), DMMessage(.dm, [.text("The bridge holds.")]),
                            .table("Go on."), DMMessage(.dm, [.text("PRIVATETURN, for one player.\n\nA) PRIVATEOPTION\nB) Hide\nC) Shout")]),
                            .table("A) PRIVATEOPTION"), DMMessage(.dm, [.text("It is done.")])], for: s, chapter: 1)
        var kit = PartyPlayer(name: "Ana", character: "Kit")
        kit.inbox = [PrivateBeat(text: "PRIVATEBEAT")]
        var party = Party()
        party.players = [PartyPlayer(name: "Bo", character: "Bram"), kit]       // the host's Bram never learned the rider's true name
        store.saveParty(party, for: s)
        store.saveWorld(world(), for: s)
        store.saveVisualGuide(VisualGuide(style: "", entries: [VisualEntry(key: "mask", kind: "character", name: "TRUENAME", look: "a scar")]), for: s)
        for f in ["mill.jpg", "bridge.jpg", "private.jpg"] { try Data([1]).write(to: store.artDir(s).appendingPathComponent(f)) }
        store.saveIllustrations([
            Illustration(chapter: 1, turn: 0, scene: "SCENEWORD", cast: ["CASTWORD"], place: "HIDDENPLACE", file: "mill.jpg", backend: "test", chosen: true),
            Illustration(chapter: 1, turn: 1, scene: "SCENEWORD", cast: [], place: nil, file: "bridge.jpg", backend: "test", chosen: true),
            Illustration(chapter: 1, turn: 2, scene: "SCENEWORD", cast: [], place: nil, file: "private.jpg", backend: "test", chosen: true),
        ], for: s)

        let found = ChapterPages.fromFiles(1, of: s, store: store, maySee: { $0.turn != 2 })
        let page = try XCTUnwrap(found.page)
        XCTAssertEqual(page.scenes.map(\.file), ["mill.jpg", "bridge.jpg"])
        XCTAssertEqual(page.scenes[1].words?.body, "The bridge holds.", "a secret move leaves no gap in the turns")
        XCTAssertEqual(page.happened, ["Kit leaves the mill."])
        XCTAssertEqual(page.choices, [])
        XCTAssertTrue(try XCTUnwrap(page.scenes[0].words).body.hasPrefix("The mill burns."))
        let all = String(describing: found) + page.scenes.compactMap(\.caption).joined()
        for marker in ["SCENEWORD", "CASTWORD", "HIDDENPLACE", "KITONLY", "SECRETMOVE", "PRIVATEBEAT", "VAULTWORD", "PRIVATETURN", "PRIVATEOPTION", "private.jpg", "TRUENAME", "SECRETWORD"] {
            XCTAssertFalse(all.contains(marker), "the page tells \(marker)")
        }
    }
}
