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
        XCTAssertEqual(c.waitingOn(here: [kit, sam, ana]), [kit])
        c.apply(.vote("A"), by: kit)
        XCTAssertTrue(c.isComplete(here: [kit, sam, ana]))
        XCTAssertEqual(c.winner(turns: [:]), "A", "the call beats the leans")
    }

    func testACallDoesntWaitForAPlayerWhoIsntHere() {
        let c = spotlight()
        XCTAssertEqual(c.waitingOn(here: [sam, ana]), [])
        XCTAssertTrue(c.isComplete(here: [sam, ana]))
        XCTAssertFalse(c.isComplete(here: []), "nothing goes while nobody is here")
        var made = c
        made.apply(.vote("A"), by: kit)
        XCTAssertFalse(made.isComplete(here: []))
        XCTAssertTrue(made.isComplete(here: [sam]), "a call that was made stands")
    }

    func testTheDMHearsWhyACallWasntMade() {
        var c = spotlight()
        c.apply(.vote("B"), by: sam)
        let away = c.message(name: name, turns: [:], gone: .away)
        XCTAssertTrue(away.contains("Kit stepped away before choosing. If it can wait, hold it for Kit (held_decisions); "
                                    + "if not, Kit's autopilot wishes decide."), away)
        XCTAssertFalse(away.contains("didn't decide"), away)
        XCTAssertTrue(away.contains("Refuse"), "the leans still go along: \(away)")
        let left = c.message(name: name, turns: [:], gone: .left)
        XCTAssertTrue(left.contains("Kit left the table before choosing. Kit's autopilot wishes decide."), left)
        XCTAssertFalse(left.contains("held_decisions"), left)
    }

    func testWhyACallGoesWithoutItsPlayer() {
        var c = spotlight()
        var party = Party()
        var kits = PartyPlayer(name: "Kit", character: "Mara")
        kits.id = kit
        party.players = [kits, PartyPlayer(name: "Sam")]
        XCTAssertNil(party.gone(from: c), "here, and still thinking")
        party.players[0].present = false
        XCTAssertEqual(party.gone(from: c), .away)
        XCTAssertEqual(party.label(of: kit, in: c), "Kit (Mara)")
        party.players.removeFirst()
        XCTAssertEqual(c.callName { _ in "A player" }, "A player")
        c.deciderLeft = PartyChoice.Left(name: "Kit", label: "Kit (Mara)")
        XCTAssertEqual(c.callName { _ in "A player" }, "Kit")
        XCTAssertEqual(party.gone(from: c), .left)
        XCTAssertEqual(party.name(of: kit, in: c), "Kit")
        XCTAssertEqual(party.label(of: kit, in: c), "Kit (Mara)")
        XCTAssertEqual(party.name(of: ana, in: c), "A player")
        c.apply(.vote("A"), by: kit)
        XCTAssertNil(party.gone(from: c), "they had chosen before they went")
        c.decider = nil
        XCTAssertNil(party.gone(from: c), "a vote is nobody's call")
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
