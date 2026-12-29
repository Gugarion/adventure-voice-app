import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A look in prose becomes one line per fact. The examples are shared with the converter on the PC.
final class LookSplitTests: XCTestCase {
    private struct Example: Decodable {
        let prose: String
        let lines: [[String]]
        let left: [String]
        let figure: [String]
    }

    func testTheSharedExamples() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tools/look-split/examples.json")
        guard let data = try? Data(contentsOf: file) else { throw XCTSkip("The examples aren't next to the tests here.") }
        let examples = try JSONDecoder().decode([Example].self, from: data)
        XCTAssertGreaterThan(examples.count, 20)
        for e in examples {
            let r = LookSplit.split(e.prose)
            XCTAssertEqual(r.lines.map { [$0.key, $0.text] }, e.lines, e.prose)
            XCTAssertEqual(r.left, e.left, e.prose)
            XCTAssertEqual(r.figure, e.figure, e.prose)
        }
    }

    func testOneLinePerFact() {
        let r = LookSplit.split("Black hair. Green coat. A black beard.")
        XCTAssertEqual(r.lines, [LookTrait(key: "hair", text: "Black hair, black beard"), LookTrait(key: "clothing", text: "Green coat")])
    }

    /// Words about a figure never slip into the line beside them.
    func testAFigureIsNeverPlaced() {
        for look in ["A girl of 14 with a full bust under a tight bodice, red hair.", "A girl of 14, wide hips, thick thighs, red hair."] {
            let r = LookSplit.split(look)
            XCTAssertEqual(r.lines.first { $0.key == "hair" }?.text, "red hair")
            XCTAssertFalse(r.figure.isEmpty)
            XCTAssertNil(DossierRules.text(r.lines).range(of: "bust|hips|thighs", options: .regularExpression))
        }
    }
}
