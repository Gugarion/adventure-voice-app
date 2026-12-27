import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The context builder: what the DM reads each turn stays within budget however big the world grows, the
/// right entries are kept in full, named entries are recalled, and the chapter limits come from the budget.
/// Every name here is made up.
final class ContextBuilderTests: XCTestCase {
    private func world(extra: Int) -> World {
        var w = World()
        w.entries = [
            WorldEntry(id: "knight", kind: .person, name: "Ser Rowan", known: "The player's knight.", revealed: true, lastChapter: 1),
            WorldEntry(id: "galeford", kind: .settlement, name: "Galeford", known: "A market town.", revealed: true, lastChapter: 1),
            WorldEntry(id: "mill", kind: .place, name: "Galeford mill", known: "By the river.", revealed: true,
                       links: [WorldLink(rel: .locatedIn, to: "galeford")], lastChapter: 1),
            WorldEntry(id: "oath", kind: .thread, name: "The broken oath", known: "Someone forged the king's seal.", lastChapter: 1),
            WorldEntry(id: "ruling", kind: .custom, name: "Guest right", known: "Hosts may not harm guests.", tier: .locked, lastChapter: 1),
        ]
        for i in 0..<extra {
            w.entries.append(WorldEntry(id: "npc-\(i)", kind: .person, name: "Villager \(i)",
                                        known: String(repeating: "A local with a long and detailed story to tell. ", count: 4),
                                        lastChapter: i % 10))
        }
        return w
    }

    private func input(_ w: World, chapter: Int = 10) -> ContextBuilder.Input {
        ContextBuilder.Input(rules: String(repeating: "rule ", count: 2000), notes: "Premise and current state.", world: w,
                             party: ["knight"], place: "galeford", chapter: chapter,
                             lastScene: [String(repeating: "The road goes on. ", count: 1_000), "The gate creaks open."])
    }

    func testTheRequestStaysWithinBudgetHoweverBigTheWorld() {
        let b = ContextBuilder()
        for n in [0, 50, 500, 5000] {
            let plan = b.plan(input(world(extra: n)))
            XCTAssertLessThanOrEqual(plan.tokens(.digest), b.budget.digest + 1, "digest at \(n)")
            XCTAssertLessThanOrEqual(plan.tokens(.index), b.budget.index + 1, "index at \(n)")
            XCTAssertLessThanOrEqual(plan.tokens(.lastScene), b.budget.lastScene, "last scene at \(n)")
            XCTAssertEqual(plan.digest.count + plan.index.count + plan.left.count, n + 5)
        }
    }

    func testPartyRulingsThreadsAndThePlaceComeFirst() {
        let plan = ContextBuilder().plan(input(world(extra: 5000)))
        XCTAssertEqual(Array(plan.digest.prefix(5)).sorted(), ["galeford", "knight", "mill", "oath", "ruling"])
    }

    func testRecentEntriesBeatOldOnes() {
        let plan = ContextBuilder().plan(input(world(extra: 500), chapter: 10))
        let recent = plan.digest.compactMap { id in world(extra: 500).entry(id) }.filter { $0.id.hasPrefix("npc-") }.prefix(20)
        XCTAssertFalse(recent.isEmpty)
        XCTAssertTrue(recent.allSatisfy { $0.lastChapter >= 8 })
    }

    func testRetiredEntriesAreLeftOut() {
        var w = world(extra: 0)
        w.entries[1].status = .retired
        let plan = ContextBuilder().plan(input(w))
        XCTAssertFalse(plan.digest.contains("galeford") || plan.index.contains("galeford") || plan.left.contains("galeford"))
    }

    func testSecretsAndOwnVersionsReachTheDM() {
        var e = WorldEntry(id: "old-king", kind: .ruler, name: "King Osric", known: "Died of fever.", secret: "Poisoned by his steward.")
        e.knownBy = [WorldEntry.Knowing(character: "squire", version: "Fell from his horse.")]
        let text = ContextBuilder.entryText(e, in: World(entries: [e]))
        XCTAssertTrue(text.contains("SECRET: Poisoned by his steward."))
        XCTAssertTrue(text.contains("squire (believes: Fell from his horse.)"))
    }

    func testTheLastSceneKeepsItsEnd() {
        let b = ContextBuilder()
        XCTAssertEqual(b.lastSceneText([]), "")
        XCTAssertEqual(b.lastSceneText([" ", ""]), "")
        XCTAssertEqual(b.lastSceneText(["Kit knocks.", "The gate creaks open."]),
                       ContextBuilder.lastSceneHead + "\nKit knocks.\n\nThe gate creaks open.", "oldest first")
        let filler = String(repeating: "The road goes on. ", count: 1_000)
        XCTAssertEqual(b.lastSceneText([filler, "The gate creaks open."]),
                       ContextBuilder.lastSceneHead + "\nThe gate creaks open.", "an earlier turn that doesn't fit is left out")
        let long = b.lastSceneText([filler + "The gate creaks open."])
        XCTAssertTrue(long.hasSuffix("The gate creaks open."), "a turn too long by itself loses its beginning")
        XCTAssertTrue(long.hasPrefix(ContextBuilder.lastSceneHead + "\nThe road goes on."))
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(long), b.budget.lastScene)
        let unspaced = b.lastSceneText([String(repeating: "\u{9053}", count: 20_000)])
        XCTAssertGreaterThan(unspaced.count, ContextBuilder.lastSceneHead.count + 1_000, "a language without spaces keeps its end too")
    }

    func testTheHandoverKeepsWhoSpeaksAndLeavesOutTheRest() {
        let turn = """
            The door gives.
            {pip|whispering} "Something is still trying."
            {kit} "Then we go in."
            [[scene: a cellar door | cast: kit, pip | place: cellar]]
            [[snap]]
            [[your call: kit]] Kit reaches for the latch.
            A) Stop
            B) Knock first
            """
        let messages = [
            DMMessage.table("Begin Chapter 2."), DMMessage(.dm, [.text(turn)]),
            DMMessage(.table, [.said("How many coins do I have?", by: nil)]), DMMessage(.dm, [.text("[You have 12 coins.]")]),
        ]
        let scene = ChapterHandover.lastScene(of: messages)
        XCTAssertEqual(scene.texts, ["""
            The door gives.
            {pip|whispering} "Something is still trying."
            {kit} "Then we go in."
            Kit reaches for the latch.
            """])
        XCTAssertEqual(scene.place, "cellar")
        XCTAssertFalse(ChapterHandover.isOutOfCharacter("[You have 12 coins.] The road bends."))
        XCTAssertFalse(ChapterHandover.isOutOfCharacter("[[scene: a road | cast: kit]]"))
    }

    func testTheHandOverKeepsAQuestionWithoutItsAnswers() {
        let turn = """
            The door gives.
            [[ask: pip]] Who taught you that knock?
            A) My sister
            B) Nobody
            [[ask: kit, mira | private | otherwise: you keep it]] Do you say what you saw?
            A) Say it
            B) Keep it
            [[moment: choice]]
            A) Go in
            B) Go back
            C) Wait
            [[scene: a cellar door | cast: kit, pip | place: cellar]]
            """
        let scene = ChapterHandover.lastScene(of: [DMMessage.table("Begin Chapter 2."), DMMessage(.dm, [.text(turn)])])
        XCTAssertEqual(scene.texts, ["The door gives.\nWho taught you that knock?\n(Asked kit, mira in private: Do you say what you saw?)"])
        XCTAssertEqual(scene.place, "cellar")
    }

    func testTheHandoverLeavesOutSessionZero() {
        let messages = [
            DMMessage.table("Begin Chapter 1."), DMMessage(.dm, [.text("What kind of story?")]),
            DMMessage(.table, [.said("A quiet one.", by: nil)]),
            DMMessage(.dm, [.text("Then here we go."), .toolCall(DMToolCall(id: "b", name: "save_bible", input: [:])), .text("The road bends.")]),
        ]
        let state = SessionZero.state(chapter: 1, messages: messages, bibleWasEmpty: true)
        XCTAssertEqual(ChapterHandover.lastScene(of: messages, setup: state).texts, ["The road bends."])
    }

    func testTheHandoverReadsTheLastTurnsWithoutMarkersOrHiddenExchanges() {
        let options = "\n\nA) Walk on\nB) Rest\nC) Turn back"
        let call = DMPart.toolCall(DMToolCall(id: "t1", name: "save_bible", input: [:]))
        let result = DMPart.toolResult(DMToolResult(callID: "t1", text: "Saved.", isError: false))
        let messages = [
            DMMessage.table("Begin Chapter 1."),
            DMMessage(.dm, [.text("One." + options)]),
            DMMessage(.table, [.said("A) Walk on", by: nil)]),
            DMMessage(.dm, [.text("Two.\n[[scene: a mill at dusk | cast: kit | place: mill]]" + options)]),
            DMMessage(.table, [.said("B) Rest", by: nil)]),
            DMMessage(.dm, [.text("Three."), call]),
            DMMessage(.table, [result]),
            DMMessage(.dm, [.text("Still three." + options)]),
            DMMessage(.table, [.text(ApplyNow.dmNote(rulesChanged: false))]),
            DMMessage(.dm, [.text("[The ferry is red, not blue.]")]),
            DMMessage(.table, [.said("C) Turn back", by: nil)]),
            DMMessage(.dm, [.text("Four.")]),
        ]
        let scene = ChapterHandover.lastScene(of: messages)
        XCTAssertEqual(scene.texts, ["Two.", "Three.\nStill three.", "Four."])
        XCTAssertEqual(scene.place, "mill")
        XCTAssertEqual(ChapterHandover.lastScene(of: []), ChapterHandover.Scene())
    }

    func testRecallAddsOnlyEntriesTheDMDoesNotHave() {
        let w = world(extra: 500)
        let b = ContextBuilder()
        let plan = b.plan(input(w))
        let missing = w.entries.first { !plan.digest.contains($0.id) }!
        let r = b.recall("Ser Rowan greets \(missing.name) at Galeford.", world: w, already: Set(plan.digest))
        XCTAssertEqual(r.ids, [missing.id])
        XCTAssertTrue(r.note?.hasPrefix("[[world]]") ?? false)
        XCTAssertNil(b.recall("Ser Rowan waits.", world: w, already: Set(plan.digest)).note)
    }

    func testStandingContextIsOneBlock() {
        XCTAssertEqual(ContextBuilder.standing(["[[table rules]]\nTone. Grim.", "  "]), "[[table rules]]\nTone. Grim.")
        XCTAssertNil(ContextBuilder.standing([]))
    }

    func testChapterLimitsComeFromTheBudget() {
        let b = ContextBuilder()
        XCTAssertEqual(b.chapterState(conversationTokens: 100_000), .ok)
        XCTAssertEqual(b.chapterState(conversationTokens: 150_000), .wrapUp)
        XCTAssertEqual(b.chapterState(conversationTokens: 180_000), .mustEnd)
        XCTAssertEqual(b.chapterState(conversationTokens: 190_000), .mustEnd)
        XCTAssertEqual(b.chapterState(conversationTokens: 300_000), .full)
        XCTAssertEqual(b.chapterState(conversationTokens: 139_999), .ok)
        XCTAssertEqual(b.chapterState(conversationTokens: 140_000), .wrapUp)
        XCTAssertEqual(b.chapterState(conversationTokens: 170_000), .mustEnd)
        XCTAssertEqual(b.chapterState(conversationTokens: 299_999), .mustEnd)
    }

    func testClipEndsAtASentence() {
        let s = String(repeating: "One sentence here. ", count: 100)
        let c = ContextBuilder.clip(s, 100)
        XCTAssertTrue(c.hasSuffix("."))
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(c), 100)
    }

    // MARK: Wired into the turn

    func testTheRulesPackSlotIsEmptyAndBudgeted() {
        let b = ContextBuilder()
        XCTAssertEqual(b.budget.rulesPack, 1_500)
        let none = b.plan(input(world(extra: 0)))
        XCTAssertEqual(none.tokens(.rulesPack), 0, "no pack exists yet: nothing is added")
        var withPack = input(world(extra: 0))
        withPack.rulesPack = String(repeating: "A rule of the pack. ", count: 1_000)
        let plan = b.plan(withPack)
        XCTAssertGreaterThan(plan.tokens(.rulesPack), 0)
        XCTAssertLessThanOrEqual(plan.tokens(.rulesPack), b.budget.rulesPack)
        XCTAssertEqual(plan.blocks.map(\.part).prefix(2), [.rules, .rulesPack])
        XCTAssertEqual(b.frozenWorld(World(), party: [], chapter: 1), "", "no world and no pack: nothing at all")
    }

    func testAWorldOf300EntriesStaysWithinBudget() {
        let b = ContextBuilder()
        let w = world(extra: 295)
        let text = b.frozenWorld(w, party: ["knight"], place: "galeford", chapter: 10)
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(text), b.budget.digest + b.budget.index + 5)
        XCTAssertTrue(text.contains("Ser Rowan"))
        XCTAssertTrue(text.contains(ContextBuilder.indexHead))
        let full = ContextBuilder.fullEntries(in: text, world: w)
        XCTAssertTrue(full.contains("knight"))
        let plan = b.plan(ContextBuilder.Input(rules: "", world: w, party: ["knight"], place: "galeford", chapter: 10))
        XCTAssertEqual(full, Set(plan.digest), "the index lines don't count as held in full")
    }

    func testAChapterFrozenByAnOlderBuildStillTellsWhatItHolds() {
        let w = world(extra: 0)
        let old = "# World (as of the start of this chapter; change it with update_world)\n- knight (person, shown to the table): Ser Rowan. The player's knight.\nMore entries (id: name): mill: Galeford mill"
        XCTAssertEqual(ContextBuilder.fullEntries(in: old, world: w), ["knight"])
    }

    func testRecallTakesThePlayersWordsFirstAndKeepsToItsCap() {
        var w = World()
        let long = String(repeating: "A long and winding history of the place. ", count: 30)    // about 550 tokens each
        w.entries = (0..<8).map { WorldEntry(id: "hall-\($0)", kind: .place, name: "Hall \(["Ash", "Birch", "Cedar", "Elm", "Fir", "Hazel", "Larch", "Oak"][$0])", known: long) }
        let b = ContextBuilder()
        let r = b.recall(["We go to Oak Hall... no, Hall Oak.", "Hall Ash, Hall Birch, Hall Cedar, Hall Elm and Hall Fir stand empty."],
                         world: w, already: [])
        XCTAssertEqual(r.ids.first, "hall-7", "the player's own words come first")
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(r.note ?? ""), b.budget.recall)
        XCTAssertLessThan(r.ids.count, 6, "the rest wait for a later move")
        // Recalled ids are read back from the note kept in the history, so they aren't sent again.
        let kept = [DMMessage(.table, [.text(r.note!), .said("We go.", by: nil)])]
        XCTAssertEqual(ContextBuilder.recalled(in: kept), Set(r.ids))
        // One entry bigger than the whole cap still comes, cut short.
        var huge = World()
        huge.entries = [WorldEntry(id: "keep", kind: .place, name: "The Keep", known: String(repeating: "Old stones. ", count: 2_000))]
        let one = b.recall("The Keep looms.", world: huge, already: [])
        XCTAssertEqual(one.ids, ["keep"])
        XCTAssertLessThanOrEqual(ContextBuilder.tokens(one.note ?? ""), b.budget.recall)
    }

    func testOldRulesNotesInTheHistoryAreLeftOut() {
        let note = "[[table rules]]\nTone. Grim."
        let saved = [DMMessage(.table, [.text(note), .said("I wait.", by: nil)]), DMMessage(.dm, [.text("You wait.")])]
        let sent = ContextBuilder.history(saved)
        XCTAssertEqual(sent[0].parts, [.said("I wait.", by: nil)])
        XCTAssertEqual(sent[1], saved[1])
    }
}
