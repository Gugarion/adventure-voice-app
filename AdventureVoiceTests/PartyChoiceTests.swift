import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Party choice: votes, added options, reactions, stances, Meanwhile moves and the result the DM gets.
final class PartyChoiceTests: XCTestCase {
    let kit = UUID(), sam = UUID(), ana = UUID()
    let options = [TurnOption(letter: "A", text: "Hide"), TurnOption(letter: "B", text: "Run"), TurnOption(letter: "C", text: "Fight")]

    func round(limit: Int? = nil, hidden: Bool = false) -> PartyChoice {
        PartyChoice.start(turn: 4, options: options, voters: [kit, sam, ana], limitMinutes: limit, hidden: hidden,
                          now: Date(timeIntervalSince1970: 0))
    }

    func name(_ id: UUID) -> String { [kit: "Kit", sam: "Sam", ana: "Ana"][id] ?? "?" }

    func testVotingAndCompletion() {
        var c = round()
        XCTAssertNil(c.ends)
        XCTAssertFalse(c.timeUp())
        XCTAssertTrue(c.apply(.vote("A"), by: kit))
        XCTAssertFalse(c.apply(.vote("A"), by: kit), "a repeat changes nothing")
        XCTAssertFalse(c.apply(.vote("Z"), by: kit), "no such option")
        XCTAssertTrue(c.apply(.vote("B"), by: kit), "a vote can change")
        c.apply(.vote("B"), by: sam)
        XCTAssertEqual(c.waitingOn(here: [kit, sam, ana]), [ana])
        XCTAssertFalse(c.isComplete(here: [kit, sam, ana]))
        XCTAssertTrue(c.isComplete(here: [kit, sam]), "someone who left stops counting")
        XCTAssertEqual(c.winner(turns: [:]), "B")
    }

    func testBehindOnlyWhenAnotherOptionLeads() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        XCTAssertFalse(c.isBehind(kit), "alone in the lead")
        c.apply(.vote("B"), by: sam)
        XCTAssertFalse(c.isBehind(kit), "a tie isn't behind")
        c.apply(.vote("B"), by: ana)
        XCTAssertTrue(c.isBehind(kit))
        XCTAssertFalse(c.isBehind(sam))
        c.apply(.vote(PartyChoice.dmPicks), by: kit)
        XCTAssertFalse(c.isBehind(kit), "letting the DM pick has nothing to be outvoted on")
    }

    func testTimeLimit() {
        let c = round(limit: 5)
        XCTAssertEqual(c.ends, Date(timeIntervalSince1970: 300))
        XCTAssertFalse(c.timeUp(now: Date(timeIntervalSince1970: 299)))
        XCTAssertTrue(c.timeUp(now: Date(timeIntervalSince1970: 300)))
    }

    func testAddedOptionEditAndWithdraw() {
        var c = round()
        XCTAssertTrue(c.apply(.writing(true), by: sam))
        XCTAssertEqual(c.writing, [sam])
        XCTAssertTrue(c.apply(.add("  Bribe the guard "), by: sam))
        XCTAssertEqual(c.writing, [], "adding ends writing")
        let mine = c.added(by: sam)
        XCTAssertEqual(mine?.letter, "D")
        XCTAssertEqual(mine?.text, "Bribe the guard")
        c.apply(.vote(mine!.id), by: kit)
        c.apply(.vote("A"), by: ana)
        XCTAssertTrue(c.apply(.add("Bribe the captain"), by: sam), "a player's one option is replaced, not added")
        XCTAssertEqual(c.options.count, 4)
        XCTAssertNil(c.votes[kit.uuidString], "editing resets the votes on it")
        XCTAssertEqual(c.votes[ana.uuidString], "A", "other votes stay")
        c.apply(.vote(mine!.id), by: kit)
        c.apply(.react(option: mine!.id, emoji: "😂"), by: ana)
        XCTAssertTrue(c.apply(.withdraw, by: sam))
        XCTAssertEqual(c.options.count, 3)
        XCTAssertNil(c.votes[kit.uuidString])
        XCTAssertNil(c.reactions[mine!.id])
        XCTAssertFalse(c.apply(.withdraw, by: sam))
        XCTAssertFalse(c.apply(.add("   "), by: kit))
        XCTAssertFalse(c.apply(.add(String(repeating: "x", count: TypedText.limit + 1)), by: kit), "too long is refused, never cut")
        XCTAssertNil(c.added(by: kit))
        XCTAssertTrue(c.apply(.add(String(repeating: "x", count: TypedText.limit)), by: kit))
        XCTAssertEqual(c.added(by: kit)?.text.count, TypedText.limit)
    }

    func testTieGoesToTheQuietestBacker() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: sam)
        XCTAssertEqual(Set(c.leaders()), ["A", "B"])
        XCTAssertEqual(c.winner(turns: [kit: 5, sam: 2]), "B")
        XCTAssertEqual(c.winner(turns: [kit: 1, sam: 2]), "A")
        XCTAssertNil(round().winner(turns: [:]), "nobody voted")
    }

    func testTheCurrentPlayerBreaksATie() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: sam)
        XCTAssertEqual(c.winner(turns: [kit: 5, sam: 2], current: kit), "A", "their pick wins, however many turns they've had")
        XCTAssertEqual(c.winner(turns: [kit: 1, sam: 2], current: sam), "B")
        c.apply(.vote("C"), by: ana)
        XCTAssertEqual(Set(c.leaders()), ["A", "B", "C"])
        var off = round()
        off.apply(.vote("A"), by: kit)
        off.apply(.vote("A"), by: sam)
        off.apply(.vote("B"), by: ana)
        XCTAssertEqual(off.winner(turns: [:], current: ana), "A", "no tie: the most votes win")
        var away = round()
        away.apply(.vote("A"), by: kit)
        away.apply(.vote("B"), by: sam)
        XCTAssertEqual(away.winner(turns: [kit: 5, sam: 2], current: ana), "B",
                       "the current player didn't vote: the quietest backer decides")
        XCTAssertTrue(c.message(name: name, turns: [:], current: ana).contains("if not, the party attempts C) Fight."))
    }

    func testReactionsCountAndAreCapped() {
        var c = round()
        XCTAssertTrue(c.apply(.react(option: "A", emoji: "🔥"), by: kit))
        c.apply(.react(option: "A", emoji: "🔥"), by: sam)
        c.apply(.react(option: "A", emoji: "😂"), by: sam)
        XCTAssertEqual(c.reactionCounts("A").first?.emoji, "🔥")
        XCTAssertEqual(c.reactionCounts("A").first?.count, 2)
        XCTAssertFalse(c.apply(.react(option: "Q", emoji: "🔥"), by: kit))
        XCTAssertFalse(c.apply(.react(option: "A", emoji: "too long"), by: kit))
        for _ in 0..<20 { c.apply(.react(option: "B", emoji: "👍"), by: ana) }
        XCTAssertEqual(c.reactionCounts("B").first?.count, 10)
    }

    func testOthersSeeOnlyTheirOwnMeanwhileAndHiddenVotes() {
        var c = round(hidden: true)
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: sam)
        c.apply(.meanwhile("I pocket the key"), by: kit)
        c.apply(.meanwhile("I watch the door"), by: sam)
        let seen = c.visible(to: sam)
        XCTAssertEqual(seen.meanwhile, [sam.uuidString: "I watch the door"])
        XCTAssertEqual(seen.votes[sam.uuidString], "B")
        XCTAssertEqual(seen.votes[kit.uuidString], "?", "who voted shows, not what")
        XCTAssertEqual(round().visible(to: nil).votes, [:])
        var open = round()
        open.apply(.vote("C"), by: ana)
        XCTAssertEqual(open.visible(to: kit).votes[ana.uuidString], "C")
    }

    func testEmojiWaitUntilAHiddenVoteCloses() {
        var c = round(hidden: true)
        c.apply(.react(option: "A", emoji: "😂"), by: kit)
        c.apply(.react(option: "B", emoji: "😠"), by: sam)
        XCTAssertEqual(c.visible(to: ana).reactions, [:], "an emoji says as much as a vote")
        XCTAssertEqual(c.visible(to: nil).reactions, [:])
        XCTAssertEqual(Set(c.reactions.keys), ["A", "B"], "they're kept for when it closes")
    }

    func testYourOwnEmojiShowDuringAHiddenVote() {
        var c = round(hidden: true)
        c.apply(.react(option: "A", emoji: "😂"), by: kit)
        c.apply(.react(option: "A", emoji: "😠"), by: sam)
        c.apply(.react(option: "B", emoji: "😠"), by: sam)
        XCTAssertEqual(c.visible(to: kit).reactions, ["A": ["\(kit.uuidString)|😂"]])
    }

    func testEmojiShowAtOnceInAnOpenVote() {
        var c = round()
        c.apply(.react(option: "A", emoji: "😂"), by: kit)
        XCTAssertEqual(c.visible(to: sam).reactions, c.reactions)
        XCTAssertFalse(c.reactions.isEmpty)
    }

    func testMessageForTheDM() {
        var c = round()
        c.apply(.add("Bribe the guard"), by: ana)
        let d = c.added(by: ana)!.id
        c.apply(.vote("B"), by: kit)
        c.apply(.vote("B"), by: sam)
        c.apply(.vote(d), by: ana)
        c.apply(.stance(.grumbling), by: ana)
        c.apply(.meanwhile("I pocket the key"), by: kit)
        c.apply(.react(option: "B", emoji: "💀"), by: ana)
        let m = c.message(name: name, turns: [:])
        XCTAssertTrue(m.hasPrefix("[[party choice]] The table voted."))
        XCTAssertTrue(m.contains("The party attempts B) Run."))
        XCTAssertTrue(m.contains("Ana wanted D) Bribe the guard (Ana's idea) and goes along, grumbling"))
        XCTAssertTrue(m.contains("Kit: I pocket the key"))
        XCTAssertTrue(m.contains("B: 💀×1"))
        XCTAssertTrue(round().message(name: name, turns: [:]).contains("Nobody voted"))
        var dm = round()
        dm.apply(.vote(PartyChoice.dmPicks), by: kit)
        XCTAssertTrue(dm.message(name: name, turns: [:]).contains("The party lets you pick"))
    }

    func testInterpretingWhatPlayersSay() {
        var c = round()
        c.apply(.add("Bribe the guard"), by: ana)
        let o = c.options
        XCTAssertEqual(PartyChoice.interpret("I vote B", options: o), .vote("B"))
        XCTAssertEqual(PartyChoice.interpret("B) Run", options: o), .vote("B"))
        XCTAssertEqual(PartyChoice.interpret("fight", options: o), .vote("C"))
        XCTAssertEqual(PartyChoice.interpret("D) Bribe the guard", options: o), .vote("p-" + ana.uuidString))
        XCTAssertEqual(PartyChoice.interpret("Let the DM pick", options: o), .vote(PartyChoice.dmPicks))
        XCTAssertEqual(PartyChoice.interpret("Meanwhile, I pocket the key", options: o), .meanwhile("I pocket the key"))
        XCTAssertEqual(PartyChoice.interpret("add an option: we climb the wall", options: o), .add("we climb the wall"))
        XCTAssertEqual(PartyChoice.interpret("We set the stable on fire", options: o), .add("We set the stable on fire"))
        XCTAssertNil(PartyChoice.interpret("  ", options: o))
    }

    func testTypingDotsShowWhoIsWritingUntilTheyAddOrStop() {
        var c = round()
        XCTAssertTrue(c.apply(.writing(true), by: kit))
        XCTAssertFalse(c.apply(.writing(true), by: kit), "already writing")
        c.apply(.writing(true), by: sam)
        XCTAssertEqual(c.writing, [kit, sam])
        XCTAssertEqual(c.visible(to: ana).writing, [kit, sam], "every phone sees who is writing")
        c.apply(.add("We climb the wall"), by: kit)
        XCTAssertEqual(c.writing, [sam], "adding ends the dots")
        c.apply(.writing(false), by: sam)
        XCTAssertTrue(c.writing.isEmpty, "cancelling ends them too")
    }

    func testGhostRowsTakeTheLettersTheOptionsWillGet() {
        var c = round()
        c.apply(.writing(true), by: kit)
        c.apply(.writing(true), by: sam)
        XCTAssertEqual(c.ghosts(except: ana).map(\.letter), ["D", "E"])
        XCTAssertEqual(c.ghosts(except: ana).map(\.player), [kit, sam])
        XCTAssertEqual(c.ghosts(except: kit).map(\.player), [sam], "your own ghost isn't shown to you")
        c.apply(.add("We climb the wall"), by: kit)
        XCTAssertEqual(c.ghosts(except: ana).map(\.letter), ["E"], "the next one moves up")
        c.apply(.writing(true), by: kit)
        XCTAssertTrue(c.ghosts(except: ana).allSatisfy { $0.player != kit }, "editing your own option isn't a new one")
        XCTAssertEqual(c.editing(except: ana), [kit])
    }

    func testANewOptionClearsTheVotesAlreadyCast() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: sam)
        c.apply(.stance(.grumbling), by: sam)
        XCTAssertTrue(c.apply(.add("We climb the wall"), by: ana))
        XCTAssertTrue(c.votes.isEmpty, "everyone votes again with the new option in")
        XCTAssertEqual(c.stances[sam.uuidString], .grumbling, "how they go along stays")
        XCTAssertEqual(c.waitingOn(here: [kit, sam, ana]), [kit, sam, ana])
    }

    func testARoundNeverOpensAgainOnATurnWhoseVoteWasSent() {
        let dm = DMMessage(.dm, [.text("The gate creaks. A) Hide B) Run")])
        let result = DMMessage(.table, [.text("[[party]] note"), .text("[[party choice]] The table voted.")])
        let toolsOnly = DMMessage(.dm, [.toolCall(DMToolCall(id: "t1", name: "save_lore", input: [:]))])
        let toolResult = DMMessage(.table, [.toolResult(DMToolResult(callID: "t1", text: "Saved."))])
        XCTAssertFalse(PartyChoice.answered(since: [dm]))
        XCTAssertTrue(PartyChoice.answered(since: [dm, result]))
        XCTAssertTrue(PartyChoice.answered(since: [dm, result, toolsOnly, toolResult]), "a DM turn with no words didn't answer it")
        let next = DMMessage(.dm, [.text("You run.")])
        XCTAssertFalse(PartyChoice.answered(since: [dm, result, toolsOnly, toolResult, next]))
    }
}
