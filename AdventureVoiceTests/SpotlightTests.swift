import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Spotlight rounds (leans, Help or Hinder, fixing whose call it is), Snap turns and Montage rounds.
final class SpotlightTests: XCTestCase {
    let kit = UUID(), sam = UUID(), ana = UUID()
    let options = [TurnOption(letter: "A", text: "Swear the oath"), TurnOption(letter: "B", text: "Refuse"), TurnOption(letter: "C", text: "Stall")]

    func spotlight() -> PartyChoice {
        PartyChoice.start(turn: 2, options: options, voters: [kit, sam, ana], limitMinutes: nil, hidden: false, decider: kit)
    }

    func name(_ id: UUID) -> String { [kit: "Kit", sam: "Sam", ana: "Ana"][id] ?? "?" }

    func testOnlyTheSpotlightPlayerDecides() {
        var c = spotlight()
        c.apply(.vote("B"), by: sam)
        c.apply(.vote("B"), by: ana)
        XCTAssertFalse(c.isComplete(here: [kit, sam, ana]), "leans don't close it")
        XCTAssertEqual(c.waitingOn(here: [sam, ana]), [kit], "it waits for its player even while they're away")
        c.apply(.vote("A"), by: kit)
        XCTAssertTrue(c.isComplete(here: [kit, sam, ana]))
        XCTAssertEqual(c.winner(turns: [:]), "A", "the call beats the leans")
    }

    func testWithoutTheirCallTheLeaningDecides() {
        var c = spotlight()
        c.apply(.vote("C"), by: sam)
        XCTAssertEqual(c.winner(turns: [:]), "C")
        XCTAssertTrue(c.message(name: name, turns: [:]).contains("Kit didn't decide in time"))
    }

    func testHelpOrHinder() {
        var c = spotlight()
        XCTAssertFalse(c.apply(.assist(help: true, text: "I steady him"), by: kit), "not on your own Spotlight")
        XCTAssertTrue(c.apply(.assist(help: true, text: "I steady him"), by: sam))
        XCTAssertTrue(c.apply(.assist(help: false, text: "I cough loudly"), by: ana))
        XCTAssertEqual(c.visible(to: sam).assists.count, 1, "committed lines show when the DM plays them")
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: ana)
        let m = c.message(name: name, turns: [:])
        XCTAssertTrue(m.hasPrefix("[[party choice]] It was Kit's call"))
        XCTAssertTrue(m.contains("Kit chose A) Swear the oath."))
        XCTAssertTrue(m.contains("Leans from the table (advice only): Ana: B) Refuse."))
        XCTAssertTrue(m.contains("Ana hinders: I cough loudly; Sam helps: I steady him"))
        XCTAssertFalse(m.contains("reluctant"), "no stances in a Spotlight")
        XCTAssertTrue(c.apply(.assist(help: true, text: ""), by: sam))
        XCTAssertNil(c.assists[sam.uuidString])
    }

    func testFixingWhoseCallItIs() {
        var c = PartyChoice.start(turn: 2, options: options, voters: [kit, sam], limitMinutes: nil, hidden: false)
        XCTAssertFalse(c.apply(.weighIn, by: sam), "already everyone's")
        XCTAssertTrue(c.apply(.claim, by: sam))
        XCTAssertEqual(c.decider, sam)
        XCTAssertFalse(c.apply(.claim, by: sam))
        c.apply(.assist(help: true, text: "Go on"), by: kit)
        XCTAssertTrue(c.apply(.weighIn, by: kit))
        XCTAssertNil(c.decider)
        XCTAssertTrue(c.assists.isEmpty)
    }

    func testSpokenForms() {
        let o = spotlight().options
        XCTAssertEqual(PartyChoice.interpret("Help: I hold the rope", options: o), .assist(help: true, text: "I hold the rope"))
        XCTAssertEqual(PartyChoice.interpret("hinder, I trip him", options: o), .assist(help: false, text: "I trip him"))
        XCTAssertEqual(PartyChoice.interpret("This should be my call", options: o), .claim)
        XCTAssertEqual(PartyChoice.interpret("Let's all weigh in!", options: o), .weighIn)
        XCTAssertEqual(PartyChoice.interpret("helpful stranger joins", options: o), .add("helpful stranger joins"))
    }

    func testSnapTurns() {
        let t = TurnParser.parse("The rope snaps!\n[[snap]]\nA) Grab the ledge\nB) Let go\nC) Swing")
        XCTAssertTrue(t.snap)
        XCTAssertEqual(t.options.count, 3)
        XCTAssertFalse(t.body.contains("snap]]"))
        XCTAssertFalse(TurnParser.parse("A) Go\nB) Stay\nC) Wait").snap)
    }

    func testMontage() {
        var party = Party()
        party.players = [PartyPlayer(name: "Ana", character: "Mara"), PartyPlayer(name: "Bo", character: "Theo")]
        party.mode = .montage
        party.planSpan = "the ride to Kell"
        XCTAssertTrue(party.mode.collectsMoves)
        XCTAssertTrue(party.mode.isOneShot)
        XCTAssertFalse(party.mode.hasRounds)
        let text = TableMoveRules.roundMessage(party, moves: [party.players[0].id: "sharpens her blade every night"])
        XCTAssertTrue(text.hasPrefix("Montage lines for the ride to Kell:"))
        XCTAssertTrue(text.contains("Ana (Mara): sharpens her blade every night"))
        XCTAssertTrue(text.contains("Bo gave no line"))
        XCTAssertTrue(party.header(speaker: nil).contains("Mode: montage, covering the ride to Kell."))
        XCTAssertTrue(party.header(speaker: nil).contains("Spotlights so far: Ana 0, Bo 0."))
        let back = RewindRules.mergeParty(current: party, saved: party)
        XCTAssertEqual(back.mode, .narrative, "a montage is one round")
    }
}
