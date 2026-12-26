import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Which rules the DM reads, and that each rule sits in the part whose stories need it.
final class DMRulesTests: XCTestCase {
    /// The real files, for tests without an app bundle.
    static let shipped: (String) -> String? = { name in
        try? String(contentsOf: CuratedUniverseTests.resources.appendingPathComponent(name + ".md"), encoding: .utf8)
    }

    private static let all = ["dm-core", DMRules.framework, "dm-setup", "dm-table", "dm-universe"]

    private func text(_ part: String) throws -> String { try XCTUnwrap(Self.shipped(part), part) }

    func testEveryStoryGetsThePartsItNeedsInOneOrder() {
        for table in [false, true] {
            for setup in [false, true] {
                for universe in [false, true] {
                    let parts = DMRules.parts(for: DMRules.Situation(table: table, setup: setup, universe: universe))
                    XCTAssertEqual(parts, Self.all.filter {
                        switch $0 {
                        case "dm-setup": return setup
                        case "dm-table": return table
                        case "dm-universe": return universe
                        default: return true
                        }
                    })
                }
            }
        }
    }

    func testTheRulesAreJoinedWithThePlayersNotesAfterTheFramework() throws {
        let all = DMRules.Situation(table: true, setup: true, universe: true)
        let joined = try DMRules.text(for: all, frameworkNotes: "Keep it brisk.\n") { "<\($0)>\n" }
        XCTAssertEqual(joined, "<dm-core>\n\n<framework>\n\n## Framework notes added in the app\nKeep it brisk.\n\n<dm-setup>\n\n<dm-table>\n\n<dm-universe>")
        XCTAssertThrowsError(try DMRules.text(for: all, frameworkNotes: "") { $0 == "dm-table" ? " \n" : $0 }) {
            XCTAssertEqual(($0 as? DMError)?.message, DMRules.missing)
        }
        XCTAssertNoThrow(try DMRules.text(for: DMRules.Situation(), frameworkNotes: "") { $0 == "dm-table" ? nil : $0 })
    }

    /// A little above today's sizes: a part that outgrows its limit costs every turn of every story it goes with.
    func testThePartsShipAndStaySmall() throws {
        let limits = ["dm-core": 24_500, "framework": 6_000, "dm-setup": 4_600, "dm-table": 11_800, "dm-universe": 1_800]
        for part in Self.all {
            let size = try text(part).replacingOccurrences(of: "\r\n", with: "\n").utf8.count
            XCTAssertGreaterThan(size, 500, part)
            XCTAssertLessThanOrEqual(size, try XCTUnwrap(limits[part]), part)
        }
        XCTAssertNil(Self.shipped("app-instructions"), "the rules in one piece are gone")
    }

    func testTheTablesMarkersAreOnlyInTheTablePart() throws {
        let markers = ["update_party", "private_beat", "[[party]]", "[[options:", "[[snap]]", "[[reconcile", "[[clock"]
        for marker in markers {
            XCTAssertTrue(try text("dm-table").contains(marker), marker)
            for part in Self.all where part != "dm-table" {
                XCTAssertFalse(try text(part).contains(marker), "\(marker) in \(part)")
            }
        }
        for part in Self.all where part != "dm-table" {
            XCTAssertFalse(try text(part).lowercased().contains("multiplayer"), part)
        }
        for marker in ["{narrator}", "[[scene:", "[[your call", "[[host note]]", "[[table rules]]"] {
            XCTAssertTrue(try text("dm-core").contains(marker), marker)
        }
        for fact in ["age as a number", "gender", "height", "build", "skin", "fitness"] {
            XCTAssertTrue(try text("dm-core").contains(fact), fact)
        }
    }

    /// A rule about a tool the DM isn't given would send it after something it can't do.
    func testEveryToolAPartNamesIsInItsStories() throws {
        let fields: Set<String> = ["ask_player", "chapter_complete", "must_show", "on_top", "worn_by", "held_decisions", "plan_span",
                                   "reaction_beat", "resolved_decisions", "universe_summary"]
        let word = try NSRegularExpression(pattern: "\\b[a-z]+(?:_[a-z]+)+\\b")
        for part in Self.all {
            let t = try text(part)
            let names = Set(word.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range, in: t).map { String(t[$0]) } })
            let tools = Set(DMTools.tools(multiplayer: part == "dm-table").map(\.name))
            XCTAssertEqual(names.subtracting(fields).subtracting(tools), [], part)
        }
    }
}
