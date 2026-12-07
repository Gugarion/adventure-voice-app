import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Every colour the app draws comes from the theme (`.theme(.accent)` and the other roles, App/ThemeEnvironment.swift),
/// so no screen is left orange in a blue theme, or unreadable in a light one. The app can't be drawn in these tests,
/// so they read its source. `.secondary` and `.primary` as styles are fine: they are shades of the theme's text.
/// A colour that must stay the same in every theme (a picture shown on black) says so with "// any theme".
final class ThemeColourRulesTests: XCTestCase {
    /// The app's screens; Core and Engine draw nothing. Face art has its own colours (ReactionFaceViews).
    static let folders = ["Views", "App", "Multiplayer", "Art", "Voice", "Story", "Shared"]
    static let exempt: Set<String> = ["ThemeEnvironment.swift", "ReactionFaceViews.swift"]

    static let fixedColour = try! NSRegularExpression(pattern: [
        #"Color\.(orange|yellow|green|red|blue|accentColor|white|black|primary|secondary|purple|pink|teal|mint|cyan|indigo|brown|gray)\b"#,
        #"\.(foregroundStyle|foregroundColor|tint|fill|background|stroke|strokeBorder|shadow|accentColor)\((color: )?\.(orange|yellow|green|red|blue|white|black|purple|pink|teal|mint|cyan|indigo|brown|gray)\b"#,
        #"UIColor\.(system[A-Z][A-Za-z]*|orange|yellow|green|red|blue|white|black|darkGray|lightGray|gray|label)\b"#,
        #"Color\(\.(system|label|secondary)"#,
        #"Color\(red:"#,
    ].joined(separator: "|"))

    func testNoColourIsSetOutsideTheTheme() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdventureVoice")
        guard FileManager.default.fileExists(atPath: root.path) else { throw XCTSkip("The app's source isn't next to the tests here.") }
        var bad: [String] = []
        var read = 0
        for folder in Self.folders {
            guard let files = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in files where url.pathExtension == "swift" && !Self.exempt.contains(url.lastPathComponent) {
                read += 1
                let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
                for (i, l) in lines.enumerated() where !l.contains("// any theme") {
                    let code = l.components(separatedBy: "//").first ?? l
                    if Self.fixedColour.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil {
                        bad.append("\(url.lastPathComponent):\(i + 1): \(l.trimmingCharacters(in: .whitespaces))")
                    }
                }
            }
        }
        XCTAssertGreaterThan(read, 20)
        XCTAssertTrue(bad.isEmpty, "Use the theme's colours, such as .theme(.accent), .theme(.alert) or .theme(.quietText, 0.15):\n"
                      + bad.joined(separator: "\n"))
    }

    /// The check itself catches what it should and lets through what it should.
    func testTheCheckCatchesFixedColours() {
        func caught(_ s: String) -> Bool { Self.fixedColour.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
        XCTAssertTrue(caught(".foregroundStyle(.orange)"))
        XCTAssertTrue(caught(".background(Color.accentColor.opacity(0.1))"))
        XCTAssertTrue(caught(".shadow(color: .black, radius: 2)"))
        XCTAssertTrue(caught("UIColor.systemOrange.setFill()"))
        XCTAssertFalse(caught(".foregroundStyle(.secondary)"))
        XCTAssertFalse(caught(".foregroundStyle(.theme(.accent))"))
        XCTAssertFalse(caught("Color.clear.frame(height: 1)"))
    }
}
