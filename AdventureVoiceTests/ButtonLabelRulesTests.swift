import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Button and chip labels never wrap onto two lines. The app can't be drawn in these tests, so they read its
/// source: a bordered button only gets its look through `pill` (which keeps the label on one line), a borderless
/// text button and a capsule chip carry `oneLine()`, and a label allowed to wrap says why.
final class ButtonLabelRulesTests: XCTestCase {
    struct Line { let file: String; let number: Int; let text: String }

    /// Every line of the app's Swift files.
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
        XCTAssertFalse(out.isEmpty)
        return out
    }

    func where_(_ l: Line) -> String { "\(l.file):\(l.number): \(l.text.trimmingCharacters(in: .whitespaces))" }

    func testBorderedButtonsGoThroughPill() throws {
        let bad = try appLines().flatMap { $0 }.filter {
            $0.file != "ButtonLooks.swift" && $0.text.contains(".buttonStyle(.bordered")
        }
        XCTAssertTrue(bad.isEmpty, "Use .pill() or .pill(prominent: true), so the label stays on one line:\n"
                      + bad.map(where_).joined(separator: "\n"))
    }

    func testWrappingLabelsSayWhy() throws {
        let bad = try appLines().flatMap { $0 }.filter { $0.text.contains("pill(wraps: true)") && !$0.text.contains("//") }
        XCTAssertTrue(bad.isEmpty, "A label allowed to wrap needs a comment on the same line saying why:\n"
                      + bad.map(where_).joined(separator: "\n"))
    }

    /// A borderless button or a capsule chip with words in it needs oneLine() close by.
    func testTextButtonsAndChipsStayOnOneLine() throws {
        var bad: [Line] = []
        for file in try appLines() {
            for (i, l) in file.enumerated()
            where l.text.contains(".buttonStyle(.borderless)") || l.text.contains("in: Capsule())") {
                // A button's label sits just above its style; a chip's text can be a few modifiers up.
                let reach = l.text.contains("Capsule") ? 8 : 2
                let near = file[max(0, i - reach)...min(file.count - 1, i + 2)]
                    .map { $0.text.replacingOccurrences(of: "accessibilityLabel", with: "") }   // VoiceOver only
                // Words: Text("…"), Label("…"), or a button titled by a string ("Delete") or a value (more).
                let hasWords = near.contains {
                    $0.contains("Text(") || $0.contains("Label(") || $0.range(of: #"Button\((\"|[a-z]+[,)])"#, options: .regularExpression) != nil
                }
                if hasWords && !near.contains(where: { $0.contains("oneLine()") }) { bad.append(l) }
            }
        }
        XCTAssertTrue(bad.isEmpty, "Add .oneLine() to these labels:\n" + bad.map(where_).joined(separator: "\n"))
    }
}
