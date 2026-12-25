import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Windows and questions never close by themselves (Views/WindowHost.swift says why they did). The app can't be
/// drawn in these tests, so they read its source:
/// - no bare `.sheet`, `.fullScreenCover` or `.popover`: `.window` and `.fullWindow` give every window a host of its
///   own, so what opens inside it opens on top of it;
/// - a screen's own windows, questions and file pickers sit on the root of its `body` (its NavigationStack, or the
///   List, Form or stack at the top), on a line of their own;
/// - pieces of a screen (rows, cards, sections, buttons, strips, bars) never carry one: they use
///   `@Environment(\.windows)`, which opens it from the screen's root.
final class WindowRulesTests: XCTestCase {
    struct Line { let file: String; let number: Int; let text: String }

    /// The modifiers that open something over the screen.
    static let opening = try! NSRegularExpression(
        pattern: #"(^|[)}\]])\s*\.(window|fullWindow|alert|confirmationDialog|fileImporter|fileExporter|imagePlaygroundSheet|photosPicker|inspector)\("#)
    static let bare = try! NSRegularExpression(pattern: #"\.(sheet|fullScreenCover)\((isPresented|item):|\.popover\("#)
    /// What a screen's root can be: a container, or a property holding one (`libraryList`).
    static let rootView = try! NSRegularExpression(
        pattern: #"^(NavigationStack|NavigationSplitView|Form|List|VStack|ZStack|ScrollView|ScrollViewReader|TabView)\b|^(?!(if|else|switch|case|for|let|var|guard)\b)[a-z]\w*\b"#)
    /// Names of the pieces a screen is made of.
    static let piece = try! NSRegularExpression(pattern: #"(Row|Rows|Card|Section|Strip|Cell|Button|Buttons|Item|Bar|Banner|Badge|Menu)$"#)
    /// The helper itself, and the app's root, which sits above every screen.
    static let exempt: Set<String> = ["WindowHost.swift", "AdventureVoiceApp.swift"]

    func appFiles() throws -> [[Line]] {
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

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    static func indent(_ s: String) -> Int { s.prefix { $0 == " " }.count }
    static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
    /// Lines that carry on a view rather than start one.
    static func continues(_ t: String) -> Bool { ["." , "}", ")", "]", "//", "#"].contains { t.hasPrefix($0) } }

    static func structName(_ t: String) -> String? {
        let words = t.split(separator: " ").map(String.init)
        guard let i = words.firstIndex(of: "struct"), i + 1 < words.count else { return nil }
        return String(words[i + 1].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
    }

    /// The line a block or a view starting above `line` opens with, at less indent than `indent`.
    static func opener(_ lines: [Line], before line: Int, indent: Int) -> Int? {
        var i = line - 1
        while i >= 0 {
            let t = trimmed(lines[i].text)
            if !t.isEmpty, Self.indent(lines[i].text) < indent, !continues(t) { return i }
            i -= 1
        }
        return nil
    }

    /// Why the window or question on `lines[i]` isn't on the root of a screen, or nil when it is.
    static func problem(_ lines: [Line], at i: Int, in type: String?) -> String? {
        let text = lines[i].text
        guard trimmed(text).hasPrefix(".") else { return "put it on a line of its own, on the root of the screen" }
        let k = indent(text)
        var j = i - 1
        var found: Int?
        while j >= 0 {
            let t = trimmed(lines[j].text)
            if !t.isEmpty, indent(lines[j].text) < k { break }
            if !t.isEmpty, indent(lines[j].text) == k, !continues(t) { found = j; break }
            j -= 1
        }
        guard let r = found else { return "no view found for it" }
        var view = trimmed(lines[r].text)
        if view.hasPrefix("return ") { view = String(view.dropFirst(7)) }
        guard matches(rootView, view) else { return "it's on `\(view.prefix(40))`, not the root of a screen" }
        guard var e = opener(lines, before: r, indent: indent(lines[r].text)) else { return "no body found around it" }
        let stack = trimmed(lines[e].text)
        if ["NavigationStack", "CodexStack", "GuestCodexStack"].contains(where: { stack.hasPrefix($0) }),
           let outer = opener(lines, before: e, indent: indent(lines[e].text)) { e = outer }
        let enclosing = trimmed(lines[e].text)
        guard enclosing.hasPrefix("var body: some View {") || enclosing.hasPrefix("func body(content: Content) -> some View {") else {
            return "it's inside `\(enclosing.prefix(50))`, not on the root of a screen's body"
        }
        if let type, matches(piece, type) { return "\(type) is a piece of a screen: use @Environment(\\.windows)" }
        return nil
    }

    func testWindowsOpenFromTheRootOfAScreen() throws {
        let files = try appFiles()
        // View modifiers that open something count as opening it where they're used.
        var modifiers: [String] = []
        for lines in files where !Self.exempt.contains(lines.first?.file ?? "") {
            var current: String?
            for l in lines {
                let t = Self.trimmed(l.text)
                if t.contains("struct "), let name = Self.structName(t) { current = t.contains(": ViewModifier") ? name : nil }
                if let current, Self.matches(Self.opening, l.text), !modifiers.contains(current) { modifiers.append(current) }
            }
        }
        var bad: [String] = []
        for lines in files where !Self.exempt.contains(lines.first?.file ?? "") {
            var type: String?
            for (i, l) in lines.enumerated() {
                let t = Self.trimmed(l.text)
                if t.hasPrefix("//") || t.hasPrefix("///") { continue }
                if t.contains("struct "), let name = Self.structName(t) { type = name }
                let place = "\(l.file):\(l.number): \(t.prefix(70))"
                if Self.matches(Self.bare, l.text) {
                    bad.append("\(place)\n    use .window or .fullWindow on the screen's root, or windows.show inside it")
                    continue
                }
                let viaModifier = modifiers.contains { t.hasPrefix(".modifier(\($0)(") }
                guard Self.matches(Self.opening, l.text) || viaModifier else { continue }
                if let type, modifiers.contains(type) { continue }     // checked where the modifier is used
                if let why = Self.problem(lines, at: i, in: type) { bad.append("\(place)\n    \(why)") }
            }
        }
        XCTAssertTrue(bad.isEmpty, "A window, question or file picker that isn't on the root of a screen closes by itself "
                      + "when that part of the screen is redrawn (Views/WindowHost.swift):\n" + bad.joined(separator: "\n"))
    }

    /// The rule above catches the patterns that closed windows before.
    func testTheRuleCatchesWhatClosedWindowsBefore() {
        func lines(_ s: String) -> [Line] {
            s.components(separatedBy: "\n").enumerated().map { Line(file: "X.swift", number: $0.offset + 1, text: $0.element) }
        }
        // On a section: copied onto every row (New shared design, build 47).
        let section = lines("""
        struct LookEditor: View {
            var body: some View {
                Form {
                    Section {
                        Text("a")
                    }
                    .alert("Where?", isPresented: $placing) {}
                }
            }
        }
        """)
        XCTAssertNotNil(Self.problem(section, at: 6, in: "LookEditor"))
        // On a button in a row (the face editor).
        let row = lines("""
        struct FaceEditorSection: View {
            var body: some View {
                Button("Change") { editing = true }
                    .window(isPresented: $editing) {}
            }
        }
        """)
        XCTAssertNotNil(Self.problem(row, at: 3, in: "FaceEditorSection"))
        // In a helper property rather than the body.
        let helper = lines("""
        struct JoinTableView: View {
            private var finder: some View {
                Form {
                    Text("a")
                }
                .confirmationDialog("How?", isPresented: $choosing) {}
            }
        }
        """)
        XCTAssertNotNil(Self.problem(helper, at: 5, in: "JoinTableView"))
        // On the root of a screen: fine.
        let screen = lines("""
        struct LookEditor: View {
            var body: some View {
                NavigationStack {
                    Form {
                        Text("a")
                    }
                    .navigationTitle("x")
                    .alert("Where?", isPresented: $placing) {}
                }
            }
        }
        """)
        XCTAssertNil(Self.problem(screen, at: 7, in: "LookEditor"))
    }
}
