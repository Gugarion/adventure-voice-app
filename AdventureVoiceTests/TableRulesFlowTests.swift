import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A story's table rules: kept with the story, sent to the DM with every message, and set by the DM's tool.
/// Stories and words are made up.
final class TableRulesFlowTests: XCTestCase {
    private func makeStore() -> (StoryStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rules-\(UUID().uuidString)")
        return (StoryStore(root: folder), folder)
    }

    // MARK: Kept with the story

    func testRulesAreKeptInTheStorysFolderAndGoWithIt() throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let story = store.createStory(title: "The Lantern Road", bible: "")
        XCTAssertNil(store.tableRules(for: story), "a new story has no rules until someone sets them")

        var rules = TableRules()
        rules.set("pace", to: 2)
        rules.setNote("No spiders, please.", for: .content)
        store.saveTableRules(rules, for: story)
        XCTAssertEqual(store.tableRulesURL(for: story).deletingLastPathComponent().standardizedFileURL.path,
                       store.dir(story).standardizedFileURL.path, "in the story's own folder, so backups and sync carry it")

        let again = StoryStore(root: folder)            // as if the app were opened again
        let back = try XCTUnwrap(again.tableRules(for: story))
        XCTAssertEqual(back.stop("pace"), 2)
        XCTAssertEqual(back.note(.content), "No spiders, please.")

        again.removeTableRules(for: story)
        XCTAssertNil(again.tableRules(for: story))

        again.saveTableRules(rules, for: story)
        again.delete(story)
        XCTAssertFalse(FileManager.default.fileExists(atPath: again.tableRulesURL(for: story).path), "deleted with the story")
    }

    func testRulesOfOneStoryStayWithIt() {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = store.createStory(title: "The Lantern Road", bible: "")
        let b = store.createStory(title: "Salt and Ember", bible: "")
        var rules = TableRules()
        rules.set("tone", to: 0)
        store.saveTableRules(rules, for: a)
        XCTAssertNil(store.tableRules(for: b))
    }

    // MARK: Sent with every message

    func testTheNoteGoesOnlyWhenThereAreRules() throws {
        XCTAssertTrue(TableRules.turnNote(nil).isEmpty)
        var rules = TableRules()
        rules.set("difficulty", to: 2)
        let parts = TableRules.turnNote(rules)
        XCTAssertEqual(parts.count, 1)
        guard case .text(let text) = try XCTUnwrap(parts.first) else { return XCTFail("the note is plain text") }
        XCTAssertTrue(TableRules.isNote(text), "kept out of the story text the players read")
        XCTAssertTrue(text.contains("Difficulty: Hard."))
        XCTAssertFalse(TableRules.isNote("Mira opens the door."))
    }

    func testEveryLengthFollowsTheMoment() throws {
        let d = try XCTUnwrap(TableRules.dial("length"))
        for text in d.forDM { XCTAssertTrue(text.hasPrefix("Let the moment set the length"), text) }
        XCTAssertTrue(TableRules().forDM.contains("Length: Fits the scene. "), "a saved Medium reads as this now")
        XCTAssertFalse(d.forDM[d.standard].contains("words"), "its lengths are the core rules', once")
    }

    // MARK: The DM's tool

    func testTheToolOffersEveryDialWithItsStops() throws {
        let tool = TableRules.tool
        XCTAssertEqual(tool["name"]?.stringValue, TableRules.toolName)
        let props = try XCTUnwrap(tool["input_schema"]?["properties"]?.objectValue)
        for d in TableRules.dials {
            XCTAssertEqual(props[d.id]?["enum"]?.arrayValue?.compactMap(\.stringValue), d.stops, d.id)
        }
        let pages = try XCTUnwrap(props["notes"]?["properties"]?.objectValue)
        XCTAssertEqual(Set(pages.keys), Set(TableRules.notePages.map(\.rawValue)), "the Rules page's words are the house rules")
        XCTAssertEqual(props[TableRules.systemKey]?["enum"]?.arrayValue?.compactMap(\.stringValue), ["Story only", "Fate checks", "House rules"])
        XCTAssertNotNil(props[TableRules.houseRulesKey])
        for multiplayer in [false, true] {
            let names = DMTools.tools(multiplayer: multiplayer).map(\.name)
            XCTAssertTrue(names.contains(TableRules.toolName), "offered at every table")
        }
    }

    func testTheDMSetsOnlyWhatWasDiscussed() throws {
        let day = Date(timeIntervalSince1970: 1_000_000)
        let input: JSON = ["tone": "grim", "freedom": " Follow the players ",
                           "notes": ["story": "We like heists.", "content": "  "]]
        let start: TableRules = {
            var r = TableRules()
            r.set("pace", to: 0)
            r.setNote("Old words.", for: .content)
            return r
        }()
        let update = DMToolRules.applyTableRules(input, to: start, now: day)
        let rules = try XCTUnwrap(update.rules)
        XCTAssertEqual(rules.stop("tone"), 4, "stops are matched by name, whatever the case")
        XCTAssertEqual(rules.stop("freedom"), 2)
        XCTAssertEqual(rules.stop("pace"), 0, "what wasn't sent keeps its setting")
        XCTAssertEqual(rules.note(.story), "We like heists.")
        XCTAssertEqual(rules.note(.content), "", "an empty note clears it")
        XCTAssertEqual(rules.updated, day)
        XCTAssertTrue(update.summary.hasPrefix("Saved:"))
        XCTAssertTrue(update.summary.contains("Tone Grim"))
    }

    func testANewStoryStartsFromTheStandardStops() throws {
        let rules = try XCTUnwrap(DMToolRules.applyTableRules(["difficulty": "Brutal"], to: nil).rules)
        XCTAssertEqual(rules.stop("difficulty"), 3)
        XCTAssertEqual(rules.stop("tone"), TableRules.dial("tone")?.standard)
    }

    func testWrongNamesAreToldBackAndNothingUsableSavesNothing() throws {
        let mixed = DMToolRules.applyTableRules(["tone": "Grim", "pace": "Frantic", "mood": "Dark"], to: nil)
        XCTAssertEqual(mixed.rules?.stop("tone"), 4, "the good part is kept")
        XCTAssertTrue(mixed.summary.contains("pace is one of Unhurried, Steady, Brisk"))
        XCTAssertTrue(mixed.summary.contains("there is no rule called mood"))

        let none = DMToolRules.applyTableRules(["pace": "Frantic"], to: nil)
        XCTAssertNil(none.rules)
        XCTAssertTrue(none.summary.hasPrefix("Nothing was saved."))
        XCTAssertNil(DMToolRules.applyTableRules([:], to: nil).rules)
        XCTAssertNil(DMToolRules.applyTableRules(["notes": ["epilogue": "x"]], to: nil).rules, "no such page")
    }

    // MARK: The Rules page

    func testANewTableIsStoryOnly() {
        let r = TableRules()
        XCTAssertEqual(r.choice, .storyOnly, "today's behaviour")
        XCTAssertEqual(r.stop("fate"), 0, "no fate checks unless the table chooses them")
        XCTAssertTrue(r.forDM.contains("Rules: Story only."))
        XCTAssertTrue(r.forDM.contains("No fate checks."))
    }

    func testFateChecksAreOneControl() {
        var r = TableRules()
        r.choose(.fateChecks)
        XCTAssertEqual(r.stop("fate"), 1, "Big moments to start with")
        XCTAssertTrue(r.forDM.contains("Rules: Fate checks. Fate checks: Big moments."))
        r.set("fate", to: 2)
        XCTAssertEqual(r.stop("fate"), 2)
        r.choose(.storyOnly)
        XCTAssertEqual(r.stop("fate"), 0, "the Rules page turns them off")
        r.choose(.fateChecks)
        XCTAssertEqual(r.stop("fate"), 2, "back to how often they were")
        r.set("fate", to: 0)
        XCTAssertEqual(r.choice, .storyOnly, "turning the dial off is choosing Story only")
        r.set("fate", to: 1)
        XCTAssertEqual(r.choice, .fateChecks)
    }

    func testRulesSavedBeforeThePageStillLoad() throws {
        let often = try JSONDecoder().decode(TableRules.self, from: Data(#"{"stops":{"fate":2,"tone":4},"notes":{},"updated":0}"#.utf8))
        XCTAssertEqual(often.choice, .fateChecks)
        XCTAssertEqual(often.stop("fate"), 2)
        XCTAssertEqual(often.stop("tone"), 4)
        let off = try JSONDecoder().decode(TableRules.self, from: Data(#"{"stops":{"fate":0},"notes":{},"updated":0}"#.utf8))
        XCTAssertEqual(off.choice, .storyOnly)
        let future = try JSONDecoder().decode(TableRules.self, from: Data(#"{"stops":{},"notes":{},"system":"aFutureRulesPack","updated":0}"#.utf8))
        XCTAssertEqual(future.choice, .storyOnly, "a choice this build doesn't know plays as Story only")
    }

    func testHouseRulesAreFollowedAndNeverCut() throws {
        var r = TableRules()
        r.choose(.houseRules)
        XCTAssertTrue(r.forDM.contains("Rules: Story only."), "no house rules written yet")
        XCTAssertTrue(r.setHouseRules("  Anyone may spend their lucky coin once a session.  "))
        XCTAssertEqual(r.houseRulesText, "Anyone may spend their lucky coin once a session.")
        XCTAssertTrue(r.forDM.contains("Rules: House rules. Play by the table's house rules, in their words: Anyone may spend their lucky coin once a session."))
        XCTAssertEqual(r.stop("fate"), 0)
        XCTAssertTrue(r.setHouseRules(String(repeating: "a", count: TableRules.maxHouseRulesLength)))
        XCTAssertFalse(r.setHouseRules(String(repeating: "b", count: TableRules.maxHouseRulesLength + 1)), "too long is refused")
        XCTAssertEqual(r.houseRulesText.count, TableRules.maxHouseRulesLength, "and the old ones stay, whole")
        r.setNote("words", for: .rules)
        XCTAssertEqual(r.note(.rules), "", "the Rules page has the house rules instead")
        let back = try JSONDecoder().decode(TableRules.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back.choice, .houseRules)
        XCTAssertEqual(back.houseRulesText, r.houseRulesText)
    }

    func testTheDMSetsTheRulesPage() throws {
        let update = DMToolRules.applyTableRules(["rules": "house rules", "house_rules": "No one dies without their player agreeing."], to: nil)
        let rules = try XCTUnwrap(update.rules)
        XCTAssertEqual(rules.choice, .houseRules)
        XCTAssertEqual(rules.houseRulesText, "No one dies without their player agreeing.")
        XCTAssertTrue(update.summary.contains("Rules House rules"))

        let fate = try XCTUnwrap(DMToolRules.applyTableRules(["rules": "Fate checks", "fate": "Often"], to: nil).rules)
        XCTAssertEqual(fate.choice, .fateChecks)
        XCTAssertEqual(fate.stop("fate"), 2)

        let long = DMToolRules.applyTableRules(["house_rules": .string(String(repeating: "x", count: 1600)), "tone": "Grim"], to: nil)
        XCTAssertEqual(long.rules?.houseRulesText, "", "too long is never cut to fit")
        XCTAssertTrue(long.summary.contains("house_rules are at most 1500 characters"))
        let longNote = DMToolRules.applyTableRules(["notes": ["story": .string(String(repeating: "x", count: 1600))], "tone": "Grim"], to: nil)
        XCTAssertEqual(longNote.rules?.note(.story), "", "nor are a page's words")
        XCTAssertTrue(longNote.summary.contains("the words for story are at most 1500 characters"))
        XCTAssertTrue(DMToolRules.applyTableRules(["rules": "Dice"], to: nil).summary.contains("rules is one of Story only, Fate checks, House rules"))
        XCTAssertNil(DMToolRules.applyTableRules(["notes": ["rules": "x"]], to: nil).rules, "no words box on the Rules page")
    }

    // MARK: The Table rules page (the same values on every phone)

    func testOpenWorldAloneLeavesTheStoryWithoutRules() {
        // Switched on before any rules were chosen: the record holds only Open world, and the DM still gets nothing.
        let only = TableRules.settingOpenWorld(true, in: nil)
        XCTAssertEqual(only?.isOpenWorld, true)
        XCTAssertNil(TableRules.chosen(only))
        XCTAssertEqual(TableRules.turnNote(only).count, 0, "the DM still asks about rules in session zero")
        XCTAssertNil(TableRules.settingOpenWorld(false, in: only), "off again leaves nothing behind")
        // Rules chosen after it keep Open world and count as rules.
        var chosen = only!.asChosen
        chosen.set("tone", to: 4)
        XCTAssertEqual(TableRules.chosen(chosen)?.isOpenWorld, true)
        XCTAssertEqual(TableRules.turnNote(chosen).count, 1)
        // With rules chosen, switching it changes only Open world.
        let off = TableRules.settingOpenWorld(false, in: chosen)
        XCTAssertEqual(off?.isOpenWorld, false)
        XCTAssertEqual(off?.stop("tone"), 4)
        XCTAssertNotNil(TableRules.chosen(off))
    }

    func testThePageShowsEachWizardPagesValuesAndWords() {
        var rules = TableRules()
        rules.set("tone", to: 4)
        rules.setNote("A rival crew keeps turning up.", for: .story)
        rules.setHouseRules("Anyone can spend a lucky coin once a session.")
        XCTAssertEqual(rules.shown(.rules), [TableRules.Shown(title: "Rules", value: "Story only")])
        XCTAssertEqual(rules.words(.rules), "", "house rules show only while they're the choice")
        XCTAssertEqual(rules.shown(.story).map(\.title), ["Pace", "Tone", "Who steers", "World building", "Open questions"])
        XCTAssertEqual(rules.shown(.story)[1].value, "Grim")
        XCTAssertEqual(rules.words(.story), "A rival crew keeps turning up.")
        XCTAssertTrue(rules.shown(.content).isEmpty, "the Content page has words and the table's limits, no sliders")
        XCTAssertEqual(rules.shown(.table).map(\.title), ["Secrets between players"])

        rules.choose(.fateChecks)
        XCTAssertEqual(rules.shown(.rules).map(\.value), ["Fate checks", "Big moments"])
        rules.choose(.houseRules)
        XCTAssertEqual(rules.words(.rules), "Anyone can spend a lucky coin once a session.")
        XCTAssertEqual(rules.shown(.rules).map(\.value), ["House rules"])
    }
}
