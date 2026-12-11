import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A row's actions are always in sight (Views/RowActions.swift): a "…" button, with the same list in the swipe, the
/// long-press menu and VoiceOver. Swipe-only and long-press-only actions were found by nobody. The app can't be drawn
/// in these tests, so they read its source.
final class RowActionRulesTests: XCTestCase {
    struct Line { let file: String; let number: Int; let text: String }

    /// The shared piece: the only place that builds swipes, deletes and row menus.
    static let piece = "RowActions.swift"
    /// Long-press menus allowed elsewhere, each with a visible way to the same actions or too small for a button:
    /// the turn text (TurnActionsMenu) on the host and joined phones, and the PartyBar chips.
    static let contextMenuExempt: [String: Int] = ["PlayView.swift": 1, "JoinTableView.swift": 1, "PartyViews.swift": 1]

    func appLines() throws -> [[Line]] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdventureVoice")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            throw XCTSkip("The app's source isn't next to the tests here.")
        }
        var out: [[Line]] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            out.append(text.components(separatedBy: "\n").enumerated().map {
                Line(file: url.lastPathComponent, number: $0.offset + 1, text: $0.element)
            })
        }
        if out.isEmpty { throw XCTSkip("The app's source isn't next to the tests here.") }
        return out
    }

    /// Code lines only: comments say what the rules are, and may name the modifiers.
    func code(_ files: [[Line]]) -> [Line] {
        files.flatMap { $0 }.filter { !$0.text.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    func where_(_ l: Line) -> String { "\(l.file):\(l.number): \(l.text.trimmingCharacters(in: .whitespaces))" }

    func testSwipesAndDeletesGoThroughTheSharedPiece() throws {
        let bad = code(try appLines()).filter {
            $0.file != Self.piece && ($0.text.contains(".swipeActions") || $0.text.contains(".onDelete"))
        }
        XCTAssertTrue(bad.isEmpty, "A swipe or swipe-to-delete only goes on a row through .rowActions(...), which also "
                      + "shows the row's \"…\" button:\n" + bad.map(where_).joined(separator: "\n"))
    }

    func testLongPressMenusGoThroughTheSharedPiece() throws {
        let menus = code(try appLines()).filter { $0.file != Self.piece && $0.text.contains(".contextMenu") }
        var count: [String: Int] = [:]
        for l in menus { count[l.file, default: 0] += 1 }
        let bad = menus.filter { (count[$0.file] ?? 0) > (Self.contextMenuExempt[$0.file] ?? 0) }
        XCTAssertTrue(bad.isEmpty, "A long-press menu on a row goes through .rowActions(...), so its actions are also "
                      + "behind a visible \"…\" button. Exempt only with a visible way to the same actions:\n"
                      + bad.map(where_).joined(separator: "\n"))
    }

    func testTheButtonIsLabelledAndBigEnough() throws {
        let piece = try appLines().first { $0.first?.file == Self.piece } ?? []
        let text = piece.map(\.text).joined(separator: "\n")
        XCTAssertTrue(text.contains("struct RowActionsButton"), "RowActionsButton is missing")
        XCTAssertTrue(text.contains(#".accessibilityLabel("Actions for \(name)")"#), "the \"…\" button needs a VoiceOver label")
        XCTAssertTrue(text.contains("minWidth: 44, minHeight: 44"), "the \"…\" button needs a 44-point target")
        XCTAssertTrue(text.contains(".accessibilityActions"), "a row's actions are VoiceOver actions too")
    }

    func testNoSwipeHints() throws {
        // A hint to swipe is a sign of a hidden action. ("A swipe away" about pictures is about paging, not rows.)
        let hint = try NSRegularExpression(pattern: #"(?i)"[^"]*\bswipe (left|right|a|one|it|to|on)\b"#)
        let bad = code(try appLines()).filter {
            hint.firstMatch(in: $0.text, range: NSRange($0.text.startIndex..., in: $0.text)) != nil
        }
        XCTAssertTrue(bad.isEmpty, "Rows show a \"…\" button now; don't tell people to swipe:\n" + bad.map(where_).joined(separator: "\n"))
    }

    // MARK: The swipe shortcut

    typealias Item = RowActionRules.Item

    func testOneDestructiveActionSitsAtTheOuterEdge() {
        // Rename, Back up, Delete: the builder takes Delete first (outer edge), then Back up, then Rename.
        XCTAssertEqual(RowActionRules.swipe([Item(), Item(), Item(destructive: true)]), [2, 1, 0])
    }

    func testAtMostThreeAndTheDestructiveOneStays() {
        let items = [Item(), Item(), Item(), Item(), Item(destructive: true)]
        XCTAssertEqual(RowActionRules.swipe(items), [4, 1, 0])
    }

    func testMenuOnlyActionsStayOutOfTheSwipe() {
        let items = [Item(), Item(inSwipe: false), Item(inSwipe: false), Item(destructive: true)]
        XCTAssertEqual(RowActionRules.swipe(items), [3, 0])
    }

    func testNothingToSwipe() {
        XCTAssertEqual(RowActionRules.swipe([]), [])
        XCTAssertEqual(RowActionRules.swipe([Item(inSwipe: false)]), [])
    }
}
