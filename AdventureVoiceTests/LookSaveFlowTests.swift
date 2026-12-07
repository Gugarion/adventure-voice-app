import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Saving a look or the art style: the Save button stays in the toolbar while the description is checked. In
/// build 44 it was swapped for a spinner and back, and the "Did it change in the story?" alert that came up at
/// the same moment closed at once. The editors can't be driven here, so this reads their source.
final class LookSaveFlowTests: XCTestCase {
    func testSaveButtonIsNeverSwappedWhileChecking() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdventureVoice/Views/StoryViews.swift")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw XCTSkip("The app's source isn't next to the tests here.")
        }
        let saves = text.components(separatedBy: "\n").filter { $0.contains("Button(\"Save\") { save(checked: false) }") }
        XCTAssertEqual(saves.count, 2, "the look and style editors each have one Save")
        for line in saves { XCTAssertTrue(line.contains(".disabled(checking") || text.contains(".disabled(checking ||"), line) }
        XCTAssertFalse(text.contains("ProgressView().accessibilityLabel(\"Checking the"), "the check's progress shows in the form, not in place of Save")
    }
}
