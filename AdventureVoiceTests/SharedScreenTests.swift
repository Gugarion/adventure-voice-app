import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The room's shared screen ("party mode"): who stays silent, what the big screen shows, and the fate results and
/// table setting it relies on. Names and story text are made up.
final class SharedScreenTests: XCTestCase {
    private let kit = UUID(), mira = UUID(), sam = UUID()
    private static let secret = "The ferryman is the thief"

    private func seat(_ id: UUID, _ name: String, active: Bool = false, declared: Bool = false, present: Bool = true) -> TableSeat {
        TableSeat(id: id, name: name, character: "", present: present, active: active, declared: declared, taken: true)
    }

    private func state(_ entries: [TableEntry], live: String = "", busy: Bool = false) -> TableState {
        TableState(storyID: UUID(), title: "The Lantern Road", chapter: 2, entries: entries, live: live, busy: busy,
                   seats: [seat(kit, "Kit", active: true), seat(mira, "Mira"), seat(sam, "Sam")],
                   mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
    }

    private let options = [TableOption(letter: "A", text: "Cross the bridge"), TableOption(letter: "B", text: "Wait for dusk")]

    private func turn() -> [TableEntry] {
        [TableEntry(id: 0, dm: true, text: "The road ends at a river."),
         TableEntry(id: 1, dm: false, text: "Kit: I test the old rope.", fate: .setback),
         TableEntry(id: 2, dm: true, text: "The rope snaps. The far bank is still a long way off.", options: options)]
    }

    // MARK: Sound

    func testTheFlagNeedsTheHostsChoiceAndAScreen() {
        XCTAssertEqual(SharedScreen.soundFlag(hostWants: true, screenAtTable: true), true)
        XCTAssertNil(SharedScreen.soundFlag(hostWants: true, screenAtTable: false), "no screen, nothing changes")
        XCTAssertNil(SharedScreen.soundFlag(hostWants: false, screenAtTable: true), "the host hasn't chosen it")
    }

    func testPhonesInTheRoomAreSilentAndRemoteOnesAreNot() {
        // Without the flag nobody is silenced, whatever the switch says.
        XCTAssertFalse(SharedScreen.phoneIsSilent(screenPlaysSound: nil, inRoom: true, joinedNearby: true))
        // With it: a phone nearby (and the host's) is in the room until its player says otherwise.
        XCTAssertTrue(SharedScreen.phoneIsSilent(screenPlaysSound: true, inRoom: nil, joinedNearby: true))
        XCTAssertFalse(SharedScreen.phoneIsSilent(screenPlaysSound: true, inRoom: false, joinedNearby: true), "a remote player turned it off")
        // A phone over iCloud keeps its sound unless its player says it's in the room.
        XCTAssertFalse(SharedScreen.phoneIsSilent(screenPlaysSound: true, inRoom: nil, joinedNearby: false))
        XCTAssertTrue(SharedScreen.phoneIsSilent(screenPlaysSound: true, inRoom: true, joinedNearby: false))
        XCTAssertTrue(SharedScreen.inRoomByDefault(joinedNearby: true))
        XCTAssertFalse(SharedScreen.inRoomByDefault(joinedNearby: false))
    }

    func testTheScreenSpeaksOnlyWhenTheHostChoseIt() {
        var s = state(turn())
        s.display = true
        XCTAssertFalse(SharedScreen.screenSpeaks(s), "otherwise the phones read as before, and it would talk over them")
        s.screenPlaysSound = true
        XCTAssertTrue(SharedScreen.screenSpeaks(s))
        s.display = nil
        XCTAssertFalse(SharedScreen.screenSpeaks(s), "a player's phone isn't the screen")
    }

    // MARK: What the screen shows

    func testTheTurnTheMovesWithTheirFateAndTheOptions() {
        let v = SharedScreen.view(state(turn()))
        XCTAssertEqual(v.phase, .playing)
        XCTAssertEqual(v.story, "The rope snaps. The far bank is still a long way off.")
        XCTAssertEqual(v.lead, [SharedScreen.Move(text: "Kit: I test the old rope.", fate: "Fate: setback")])
        XCTAssertEqual(v.options.map(\.letter), ["A", "B"])
        XCTAssertTrue(v.options.allSatisfy { $0.count == nil }, "no vote is open")
        XCTAssertEqual(v.turn, "Kit's turn")
        XCTAssertEqual(v.players, ["Kit", "Mira", "Sam"])
    }

    func testTheStoryShowsAsItArrivesAndOptionsWaitForIt() {
        var entries = turn()
        entries.append(TableEntry(id: 3, dm: false, text: "Mira: I swim for it."))
        let streaming = SharedScreen.view(state(entries, live: "The current", busy: true))
        XCTAssertEqual(streaming.phase, .telling)
        XCTAssertEqual(streaming.story, "The current")
        XCTAssertEqual(streaming.since.map(\.text), ["Mira: I swim for it."], "the move the DM is answering")
        XCTAssertTrue(streaming.options.isEmpty)
        XCTAssertNil(streaming.turn)
        XCTAssertEqual(SharedScreen.view(state(entries, busy: true)).phase, .thinking)
    }

    func testWaitingBeforeTheStoryAndInTheLobby() {
        XCTAssertEqual(SharedScreen.view(state([])).phase, .waiting)
        var s = state(turn())
        s.lobby = true
        XCTAssertEqual(SharedScreen.view(s).phase, .waiting)
    }

    func testLiveVotesShowCountsAndWhoVoted() {
        var s = state(turn())
        var c = PartyChoice.start(turn: 2, options: options.map { TurnOption(letter: $0.letter, text: $0.text) },
                                  voters: [kit, mira, sam], limitMinutes: nil, hidden: false)
        c.apply(.vote("B"), by: mira)
        c.apply(.vote("B"), by: kit)
        c.apply(.vote(PartyChoice.dmPicks), by: sam)
        s.choice = c
        let v = SharedScreen.view(s)
        let b = v.options.first { $0.letter == "B" }
        XCTAssertEqual(b?.count, 2)
        XCTAssertEqual(b?.voters, ["Kit", "Mira"])
        XCTAssertEqual(b?.leading, true)
        XCTAssertEqual(v.options.first { $0.letter == "A" }?.count, 0)
        XCTAssertEqual(v.options.last?.text, "Let the DM pick")
        XCTAssertEqual(v.options.last?.voters, ["Sam"])
        XCTAssertEqual(v.turn, "Everyone has voted")
    }

    func testHiddenVotesShowOnlyWhoHasVoted() {
        var s = state(turn())
        var c = PartyChoice.start(turn: 2, options: options.map { TurnOption(letter: $0.letter, text: $0.text) },
                                  voters: [kit, mira, sam], limitMinutes: nil, hidden: true)
        c.apply(.vote("A"), by: mira)
        s.choice = c.visible(to: nil)
        let v = SharedScreen.view(s)
        XCTAssertTrue(v.options.allSatisfy { $0.count == nil && $0.voters.isEmpty && !$0.leading })
        XCTAssertEqual(v.turn, "Vote: waiting for Kit and Sam. Voted: Mira")
    }

    func testWhoseTurnLines() {
        var s = state(turn())
        s.mode = .spotlight
        s.spotlight = mira
        XCTAssertEqual(SharedScreen.view(s).turn, "Spotlight on Mira")
        s.mode = .encounter
        s.seats = [seat(kit, "Kit", declared: true), seat(mira, "Mira"), seat(sam, "Sam"), seat(UUID(), "Ash", present: false)]
        XCTAssertEqual(SharedScreen.view(s).turn, "Waiting for moves from Mira and Sam", "players away aren't waited on")
        s.snapFor = sam
        XCTAssertEqual(SharedScreen.view(s).turn, "Only Sam answers this one")
        s.call = TableCall(player: kit, name: "Kit", character: "", text: "Jump?", alternatives: [])
        XCTAssertEqual(SharedScreen.view(s).turn, "Waiting for Kit to make a call")
    }

    func testTheLatestPictureUpToTheTurnShown() {
        var s = state(turn())
        s.pictures = [TablePicture(id: "p0", entry: 0, key: nil, name: nil), TablePicture(id: "sheet", entry: nil, key: "kit", name: "Kit"),
                      TablePicture(id: "p2", entry: 2, key: nil, name: nil)]
        XCTAssertEqual(SharedScreen.view(s).picture?.id, "p2")
        s.pictures.removeLast()
        XCTAssertEqual(SharedScreen.view(s).picture?.id, "p0", "the last scene's picture until this one is painted")
    }

    func testOtherVotesAreListed() {
        var s = state(turn())
        s.skipVote = SkipVote(voters: [kit, mira, sam], votes: [kit.uuidString: true])
        XCTAssertEqual(SharedScreen.view(s).votes, ["Skip this moment? 1 yes, 0 no, 2 still to vote"])
    }

    func testNothingPrivateReachesTheScreen() throws {
        var you = PartyPlayer(name: "Kit", character: "Kit")
        you.inbox = [PrivateBeat(text: Self.secret)]
        var s = state(turn())
        s.you = you
        s.yourMove = Self.secret
        s.storySoFar = StorySoFar.Page(about: [Self.secret])
        s.confessions = [Self.secret]
        var c = PartyChoice.start(turn: 2, options: options.map { TurnOption(letter: $0.letter, text: $0.text) },
                                  voters: [kit, mira], limitMinutes: nil, hidden: false)
        c.apply(.meanwhile(Self.secret), by: kit)
        s.choice = c
        let shown = TableWire.forDisplay(s, world: nil)
        XCTAssertNil(shown.you)
        let v = SharedScreen.view(shown)
        XCTAssertFalse(String(describing: v).contains(Self.secret))
        let wire = String(decoding: try XCTUnwrap(TableWire.encode(.state(shown))), as: UTF8.self)
        XCTAssertFalse(wire.contains(Self.secret))
    }

    func testNamesAreAllReadOut() {
        XCTAssertEqual(SharedScreen.joined([]), "")
        XCTAssertEqual(SharedScreen.joined(["Kit"]), "Kit")
        XCTAssertEqual(SharedScreen.joined(["Kit", "Mira", "Sam", "Ash"]), "Kit, Mira, Sam and Ash")
    }

    // MARK: The host's setting

    func testTheSettingIsKeptAndSurvivesSteppingBack() throws {
        var p = Party()
        XCTAssertFalse(p.screenSound, "off until the host turns it on")
        p.screenSound = true
        let back = try JSONDecoder().decode(Party.self, from: JSONEncoder().encode(p))
        XCTAssertTrue(back.screenSound)
        let older = try JSONDecoder().decode(Party.self, from: Data(#"{"players":[]}"#.utf8))
        XCTAssertFalse(older.screenSound, "a party saved before it existed")
        XCTAssertTrue(RewindRules.mergeParty(current: p, saved: Party()).screenSound, "a host setting, not story")
    }

    // MARK: Fate results on other phones

    @MainActor
    func testTableStateCarriesEachMovesFate() {
        let dm = "The rope snaps.\n\nA) Swim\nB) Climb back\nC) Shout for help"
        let entries: [GameSession.Entry] = [
            .init(id: 0, role: .dm, text: "A river.", parsed: TurnParser.parse("A river."), dmTurn: 0),
            .init(id: 1, role: .player, text: "Kit: I test the rope.", fate: .disaster),
            .init(id: 2, role: .player, text: "Mira: I hold the lantern."),
            .init(id: 3, role: .dm, text: dm, parsed: TurnParser.parse(dm), dmTurn: 1),
        ]
        let shown = GameSession.tableEntries(entries, latest: 3, keys: [], speakers: [:], story: UUID())
        XCTAssertEqual(shown.map(\.fate), [nil, .disaster, nil, nil])
        XCTAssertEqual(shown[3].options.map(\.letter), ["A", "B", "C"], "options only on the latest turn")
        XCTAssertTrue(shown[0].options.isEmpty)
        XCTAssertEqual(shown[3].text, "The rope snaps.")
        XCTAssertEqual(shown[3].spoken, dm)
        XCTAssertNil(shown[0].spoken)
        // What a joined phone and the screen show under the move: the host's own line.
        XCTAssertEqual(shown[1].fate.map(FateCheck.shown), "Fate: disaster")
        XCTAssertEqual(SharedScreen.view(state(shown)).lead.first?.fate, "Fate: disaster")
    }

    @MainActor
    func testOnlyTheLatestTurnsGo() {
        let entries = (0..<60).map { GameSession.Entry(id: $0, role: .player, text: "Move \($0)", fate: $0 == 59 ? .cleanSuccess : nil) }
        let shown = GameSession.tableEntries(entries, latest: nil, keys: [], speakers: [:], story: UUID())
        XCTAssertEqual(shown.count, GameSession.tableEntryCount)
        XCTAssertEqual(shown.first?.id, 20)
        XCTAssertEqual(shown.last?.fate, .cleanSuccess)
    }
}
