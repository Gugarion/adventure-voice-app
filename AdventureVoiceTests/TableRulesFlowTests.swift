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
        let blocks = TableRules.turnNote(rules)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0]["type"]?.stringValue, "text")
        let text = try XCTUnwrap(blocks[0]["text"]?.stringValue)
        XCTAssertTrue(TableRules.isNote(text), "kept out of the story text the players read")
        XCTAssertTrue(text.contains("Difficulty: Hard."))
        XCTAssertFalse(TableRules.isNote("Mira opens the door."))
    }

    func testTheStandardLengthIsTheAppsUsualVoiceLength() {
        XCTAssertTrue(TableRules().forDM.contains("about 80 to 150 words"),
                      "a table on the standard stops plays as it did before it had rules")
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
        XCTAssertEqual(Set(pages.keys), Set(TableRules.Page.allCases.map(\.rawValue)))
        for multiplayer in [false, true] {
            let names = DMTools.tools(multiplayer: multiplayer).arrayValue?.compactMap { $0["name"]?.stringValue } ?? []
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
}
