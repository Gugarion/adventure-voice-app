import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The DM's notes saved one section at a time: nothing outside the named sections changes, and nothing in the Vault
/// shows. Every story here is made up.
final class NotesSectionsTests: XCTestCase {
    private typealias Edit = NotesSections.Edit

    private let modern = """
    # The Lantern Road

    ## Session zero settings
    Gentle, no gore.

    ## 1. Premise and tone
    A lamplighter walks a road of fog.

    ## Cast
    - Kit: ferry pilot.
    ### Friends
    - Orla, a baker.

    ## Current state
    Party:
    - Lark holds the lantern.

    ## 8. DM Vault (spoilers)
    - The fog is alive.
    ### Later
    - Kit stole the bell.

    """

    private var layouts: [String: String] {
        [
            "modern": modern,
            "crlf": modern.replacingOccurrences(of: "\n", with: "\r\n"),
            "level one": "# Premise\nFog.\n# Cast\nKit.\n# DM Vault\nThe bell.\n# Timeline\nDusk.\n",
            "bold": "**Premise**\nFog.\n\n**Cast**\nKit.\n\n**DM Vault**\nThe bell.\n",
            "numbered": "1. Premise\nFog.\n2. Cast\nKit.\n3. Current state: at the ford\nDusk.\n4. DM Vault\nThe bell.",
            "text first": "Notes by hand.\n\n## Premise\nFog.\n\n## DM Vault\nThe bell.",
            "title only": "# The Lantern Road\nFog.\n",
            "no headings": "Just a few lines.\nAnd one more.",
            "accents": "## Cast\nZoe\u{301} and Zo\u{EB}.\n## Current state\nCaf\u{E9}.\n## DM Vault\nThe bell.",
        ]
    }

    private func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

    private func saved(_ edits: [Edit], into notes: String, vault: Bool = false, line: UInt = #line) -> String {
        switch NotesSections.save(edits, into: notes, firstNeedsVault: vault) {
        case .success(let s): return s.text
        case .failure(let r):
            XCTFail(r.text, line: line)
            return notes
        }
    }

    private func refusal(_ edits: [Edit], into notes: String, vault: Bool = false, line: UInt = #line) -> String {
        switch NotesSections.save(edits, into: notes, firstNeedsVault: vault) {
        case .success:
            XCTFail("should have been refused", line: line)
            return ""
        case .failure(let r): return r.text
        }
    }

    private func names(_ notes: String) -> [String] { NotesSections.names(NotesSections.split(notes)) }

    // MARK: Splitting

    func testEveryLayoutRejoinsToTheSameBytes() {
        for (name, notes) in layouts {
            XCTAssertEqual(bytes(NotesSections.split(notes).map(\.raw).joined()), bytes(notes), name)
        }
        XCTAssertTrue(NotesSections.split("").isEmpty)
        XCTAssertEqual(names(modern), ["The Lantern Road", "Session zero settings", "Premise and tone", "Cast", "Current state", "DM Vault (spoilers)"])
        XCTAssertEqual(names(layouts["crlf"]!), names(modern))
        XCTAssertEqual(names(layouts["numbered"]!), ["Premise", "Cast", "Current state", "DM Vault"])
        XCTAssertEqual(names(layouts["text first"]!), ["Opening notes", "Premise", "DM Vault"])
        XCTAssertEqual(names(layouts["no headings"]!), ["Opening notes"])
    }

    func testReplacingOneSectionLeavesTheOthersAlone() {
        for (layout, notes) in layouts {
            let before = NotesSections.split(notes)
            let called = NotesSections.names(before)
            for i in before.indices {
                let after = NotesSections.split(saved([Edit(name: called[i], text: "New words.", shorter: true)], into: notes))
                XCTAssertEqual(after.count, before.count, "\(layout): \(called[i])")
                for j in after.indices where after.count == before.count {
                    if j == i {
                        XCTAssertTrue(after[j].raw.contains("New words."), layout)
                        XCTAssertEqual(bytes(after[j].head), bytes(before[j].head), layout)
                    } else {
                        XCTAssertEqual(bytes(after[j].raw), bytes(before[j].raw), "\(layout): \(called[j]) after saving \(called[i])")
                    }
                }
            }
        }
    }

    func testHeadingsWithoutMarksCountOnlyInNotesWithoutMarks() {
        XCTAssertFalse(names(modern).contains("Party"))
        XCTAssertEqual(names("Premise:\nFog.\nParty:\nLark.\n"), ["Premise", "Party"])
        // A heading inside the Vault doesn't change how the rest is read.
        XCTAssertEqual(names("**Premise**\nFog.\n**Cast**\nKit.\n## DM Vault\n### Twist\nThe bell.\n"), ["Premise", "Cast", "DM Vault"])
        XCTAssertEqual(names("## Cast\n#3 twist\nKit.\n"), ["Cast"])
    }

    // MARK: Forty facts, ten saves

    func testFortyFactsSurviveTenSaves() {
        let sections = ["Premise", "Cast", "Current state", "Open threads", "DM Vault"]
        let heads: [(String, (Int, String) -> String)] = [
            ("##", { _, n in "## \(n)" }), ("numbered ##", { i, n in "## \(i + 1). \(n)" }), ("#", { _, n in "# \(n)" }),
            ("bold", { _, n in "**\(n)**" }), ("numbered", { i, n in "\(i + 1). \(n)" }),
        ]
        for (layout, head) in heads {
            var facts = Dictionary(uniqueKeysWithValues: sections.map { ($0, [String]()) })
            var notes = sections.enumerated().map { head($0.offset, $0.element) + "\nStart.\n" }.joined(separator: "\n")
            var sent = 0, whole = 0, n = 0
            for save in 0..<10 {
                let touched = [sections[save % 5], sections[(save + 2) % 5]]
                for name in touched {
                    for _ in 0..<2 {
                        facts[name]!.append("- fact \(n) of \(name).")
                        n += 1
                    }
                }
                let edits = touched.map { Edit(name: $0, text: (["Start."] + facts[$0]!).joined(separator: "\n")) }
                notes = saved(edits, into: notes)
                sent += edits.reduce(0) { $0 + $1.text.count }
                whole += notes.count
            }
            XCTAssertEqual(n, 40)
            let split = NotesSections.split(notes)
            for name in sections {
                let body = split.first { $0.name == name }?.body ?? ""
                for fact in facts[name]! { XCTAssertTrue(body.contains(fact), "\(layout): \(fact)") }
            }
            let shown = StoryText.playerView(of: notes)
            for fact in facts["DM Vault"]! { XCTAssertFalse(shown.contains(fact), "\(layout): \(fact)") }
            XCTAssertLessThan(sent, whole, layout)
        }
    }

    // MARK: Finding a section

    func testMatching() {
        for name in ["DM Vault", "dm vault", "## 8. DM Vault", "**DM Vault**", "DM Vault (spoilers)", "DM Vault:"] {
            XCTAssertTrue(saved([Edit(name: name, text: "- New.")], into: modern).contains("## 8. DM Vault (spoilers)\n- New."), name)
        }
        XCTAssertEqual(saved([Edit(name: "DM Vault (spoilers)", text: "New.")], into: "## Cast\nKit.\n## DM Vault\nOld.\n"), "## Cast\nKit.\n## DM Vault\nNew.\n")
        let chapters = "## Cast\nKit.\n## DM Vault (chapter 1)\nThe bell.\n"
        XCTAssertTrue(refusal([Edit(name: "DM Vault (chapter 2)", text: "The fog.")], into: chapters).contains("There is no section"))
        XCTAssertTrue(saved([Edit(name: "DM Vault (chapter 2)", text: "The fog.", isNew: true)], into: chapters).contains("The bell."))
        XCTAssertTrue(saved([Edit(name: "DM's Vault", text: "New.")], into: "## Cast\nKit.\n## DM\u{2019}s Vault\nOld.\n").contains("Vault\nNew."))
        // Its own heading, repeated in the text, isn't kept twice.
        XCTAssertEqual(saved([Edit(name: "Cast", text: "## Cast\n- Kit.")], into: "## Cast\nOld.\n"), "## Cast\n- Kit.\n")
    }

    func testUnknownNewAndRepeatedNames() {
        let typo = refusal([Edit(name: "Curent state", text: "x")], into: modern)
        XCTAssertTrue(typo.contains("There is no section \"Curent state\". The sections are: The Lantern Road, Session zero settings"), typo)
        XCTAssertTrue(typo.hasSuffix("Nothing was saved."))
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "x", isNew: true)], into: modern).contains("already exists"))
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "x"), Edit(name: "## cast", text: "y")], into: modern).contains("twice"))
        let two = "## Cast\nKit.\n## Cast\nOrla.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "x")], into: two).contains("Use \"Cast (1)\" or \"Cast (2)\"."))
        XCTAssertEqual(saved([Edit(name: "Cast (2)", text: "Lark.")], into: two), "## Cast\nKit.\n## Cast\nLark.\n")
    }

    func testAnotherBracketIsAnotherSection() {
        let notes = "## Cast (allies)\nKit.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast (villains)", text: "Orla.")], into: notes).contains("There is no section"))
        XCTAssertEqual(saved([Edit(name: "Cast (villains)", text: "Orla.", isNew: true)], into: notes),
                       "## Cast (allies)\nKit.\n\n## Cast (villains)\nOrla.\n")
        XCTAssertEqual(saved([Edit(name: "Cast", text: "Lark.")], into: notes), "## Cast (allies)\nLark.\n")
        XCTAssertTrue(refusal([Edit(name: "Cast (villains)", text: "Orla.")], into: "## Cast\nKit.\n").contains("There is no section"))
        XCTAssertEqual(names(saved([Edit(name: "Cast (allies)", text: "Kit."), Edit(name: "Cast (villains)", text: "Orla.")], into: "")),
                       ["Cast (allies)", "Cast (villains)"])
        let twice = "## Cast (allies)\nKit.\n## Cast (allies)\nOrla.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast (allies)", text: "x", isNew: true)], into: twice).contains("Two sections"))
    }

    func testAHeadingTheAppDoesNotKnowIsNotDroppedSilently() {
        let notes = "**Cast**\nKit.\n**Relationships**\nKit owes Orla.\n**DM Vault**\nThe bell.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "Kit and Lark.")], into: notes).contains("also holds \"Relationships\""))
        XCTAssertTrue(saved([Edit(name: "Cast", text: "Kit.\n### Relationships\nPaid.")], into: notes).contains("**Relationships**\nPaid."))
        XCTAssertFalse(saved([Edit(name: "Cast", text: "Kit.", shorter: true)], into: notes).contains("Relationships"))
        let numbered = "1. Cast\nKit.\n2. Relationships\nKit owes Orla.\n3. DM Vault\nThe bell.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "Kit.")], into: numbered).contains("Relationships"))
        let inline = "**Cast:** Kit.\n**Relationships:** Kit owes Orla.\n"
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "Kit.")], into: inline).contains("Relationships"))
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "Kit.")], into: "**Cast**\nKit.\n**Relationships:** Kit owes Orla.\n").contains("Relationships"))
        XCTAssertTrue(refusal([Edit(name: "The Lantern Road", text: "Foggy.")], into: "# The Lantern Road\n**Magic**\nCosts blood.\n## Universe Vault\nOld gods.\n")
            .contains("also holds \"Magic\""))
        // A list in numbered notes can change freely, and so can the words after a label.
        _ = saved([Edit(name: "Open threads", text: "1. Pay the ferry")], into: "6. Open threads\n1. Find Orla\n2. Pay the ferry\n7. Chapter log\nDusk.\n")
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "1. Kit\n2. Orla\n3. Lark\n4. Tam")],
                              into: "3. Cast\n1. Kit\n2. Orla\n3. Lark\n4. Tam\n4. Relationships\nKit owes Orla.\n5. DM Vault\nThe bell.\n").contains("Relationships"))
        _ = saved([Edit(name: "Cast", text: "- Kit: retired.")], into: "**Cast**\n**Kit:** pilot.\n")
        // With "#" headings the DM sees the same sections as the app, so a bold line is only text.
        _ = saved([Edit(name: "Cast", text: "Lark.")], into: "## Cast\n**Friends**\nKit.\n")
    }

    func testATitleAndAVaultTakeAnyNewSection() {
        let notes = "# The Lantern Road\nMisty.\n\n## Universe Vault\nOld gods.\n"
        XCTAssertEqual(saved([Edit(name: "Lamp prices", text: "Two coins.", isNew: true)], into: notes),
                       "# The Lantern Road\nMisty.\n\n## Lamp prices\nTwo coins.\n\n## Universe Vault\nOld gods.\n")
        XCTAssertTrue(refusal([Edit(name: "The Lantern Road", text: "Misty.\n### Timeline\nDusk.")], into: notes).contains("a section of its own"))
        // The whole notes pasted under the title would leave a second copy of the cast.
        XCTAssertTrue(refusal([Edit(name: "The Lantern Road", text: "Misty.\n## Cast\nLark.")], into: "# The Lantern Road\nMisty.\n## Cast\nKit.\n")
            .contains("a section of its own"))
    }

    func testNewSectionsStandInFrontOfTheVault() {
        XCTAssertEqual(saved([Edit(name: "Factions", text: "The Lamp Guild.", isNew: true)], into: "## Cast\nKit.\n\n## DM Vault\nThe bell.\n"),
                       "## Cast\nKit.\n\n## Factions\nThe Lamp Guild.\n\n## DM Vault\nThe bell.\n")
        XCTAssertEqual(saved([Edit(name: "Factions", text: "The Lamp Guild.", isNew: true)], into: "## Cast\nKit.\n"),
                       "## Cast\nKit.\n\n## Factions\nThe Lamp Guild.\n")
        XCTAssertEqual(names(saved([Edit(name: "DM Vault", text: "The bell.", isNew: true)], into: "## Cast\nKit.\n")), ["Cast", "DM Vault"])
        let notes = saved([Edit(name: "Universe Vault", text: "Old gods.", isNew: true)], into: "# Cast\nKit.\n# DM Vault\nThe bell.\n")
        XCTAssertEqual(names(notes), ["Cast", "DM Vault", "Universe Vault"])
        XCTAssertFalse(StoryText.playerView(of: notes).contains("Old gods"))
        XCTAssertEqual(names(saved([Edit(name: "Cast", text: "Kit.", isNew: true)], into: "# The Lantern Road\nFog.\n")), ["The Lantern Road", "Cast"])
        // Notes without "#" take only the names the app can find again.
        XCTAssertTrue(refusal([Edit(name: "Lamp prices", text: "x", isNew: true)], into: "**Premise**\nFog.\n").contains("can only take these new sections"))
        XCTAssertEqual(names(saved([Edit(name: "Factions", text: "Guild.", isNew: true)], into: "**Premise**\nFog.\n")), ["Premise", "Factions"])
    }

    // MARK: What the DM sends

    func testHeadingsInTheTextArePushedDeeper() {
        let notes = saved([Edit(name: "Cast", text: "# Friends\n- Kit.\n## Close\n- Orla.")], into: "## Cast\nOld.\n\n## Timeline\nDusk.\n")
        XCTAssertEqual(notes, "## Cast\n### Friends\n- Kit.\n#### Close\n- Orla.\n\n## Timeline\nDusk.\n")
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "- Kit.\n## Timeline\nDusk.")], into: notes).contains("a section of its own"))
    }

    func testSecretsStayInTheVault() {
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "- Kit.\n## DM Vault\nThe bell.")], into: modern).contains("start of the Vault"))
        XCTAssertTrue(refusal([Edit(name: "Cast", text: "1. Kit\n2. Find the vault key")], into: modern).contains("\"2. Find the vault key\""))
        XCTAssertTrue(saved([Edit(name: "Cast", text: "- Find the vault key")], into: modern).contains("- Find the vault key"))
        let notes = saved([Edit(name: "DM Vault", text: "### Plan\n1. The vault opens\n**DM Vault**\n- The bell.")], into: modern)
        XCTAssertFalse(StoryText.playerView(of: notes).contains("bell"))
    }

    func testAMuchShorterTextNeedsAYes() {
        let notes = "## Cast\n" + String(repeating: "x", count: 1000) + "\n"
        func cast(_ n: Int, shorter: Bool = false) -> [Edit] { [Edit(name: "Cast", text: String(repeating: "y", count: n), shorter: shorter)] }
        XCTAssertTrue(refusal(cast(399), into: notes).contains("(399 against 1000 characters)"))
        _ = saved(cast(400), into: notes)
        _ = saved(cast(10, shorter: true), into: notes)
        _ = saved(cast(1), into: "## Cast\n" + String(repeating: "x", count: 400) + "\n")
    }

    func testAllOrNothing() {
        let r = refusal([Edit(name: "Cast", text: "- Kit."), Edit(name: "Casst", text: "x"), Edit(name: "Timeline", text: "y")], into: modern)
        XCTAssertTrue(r.contains("\"Casst\"") && r.contains("\"Timeline\""), r)
        guard case .failure(let bad) = NotesSections.save([["name": "Cast"], ["text": "x"]] as [JSON], into: modern, firstNeedsVault: true) else {
            return XCTFail("should have been refused")
        }
        XCTAssertEqual(bad.problems.count, 2)
    }

    func testTheFirstSaveHoldsTheVault() {
        XCTAssertEqual(refusal([Edit(name: "Premise", text: "Fog.")], into: "\n", vault: true), NotesSections.firstSave.text)
        let notes = saved([Edit(name: "DM Vault", text: "The bell."), Edit(name: "Premise", text: "Fog.")], into: "", vault: true)
        XCTAssertEqual(notes, "## Premise\nFog.\n\n## DM Vault\nThe bell.\n")
    }

    // MARK: What players may see

    func testEveryVaultHeadingHides() {
        for head in ["**DM Vault**", "DM Vault:", "8) DM Vault", "**8. DM Vault**", "DM Vault: the bell is a key.", "Universe Vault", "### DM's Vault"] {
            XCTAssertFalse(StoryText.playerView(of: "**Premise**\nFog.\n\(head)\nThe bell is a key.\n").contains("bell"), head)
        }
        XCTAssertFalse(StoryText.playerView(of: "## DM Vault\n#3 twist\nThe bell.\n").contains("bell"))
        XCTAssertEqual(StoryText.playerView(of: "## Cast\r\nKit.\r\n## DM Vault\r\nThe bell.\r\n"), "## Cast\r\nKit.")
        // Nested in another section, first in the notes, and twice.
        XCTAssertEqual(StoryText.playerView(of: "## Cast\nKit.\n### DM Vault\nBell.\n#### More\nBell.\n## Timeline\nDusk."), "## Cast\nKit.\n## Timeline\nDusk.")
        XCTAssertEqual(StoryText.playerView(of: "## DM Vault\nBell.\n## Cast\nKit.\n## Universe Vault\nBell.\n"), "## Cast\nKit.")
    }

    /// Many made-up layouts, the same ones every run: nothing is lost, nothing else changes, and no secret shows.
    func testRandomLayouts() {
        var state: UInt64 = 0x5EED
        func pick(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
        let heads = ["# Title", "## Cast", "## Premise", "### Friends", "**Cast**", "2. Premise", "Party:", "Current state: at the ford", "#3 lamp", "## Timeline"]
        let vaults = ["## DM Vault", "# DM Vault", "### DM Vault", "**DM Vault**", "8. DM Vault", "DM Vault:"]
        for round in 0..<3000 {
            let end = pick(4) == 0 ? "\r\n" : "\n"
            var lines: [String] = []
            for i in 0..<pick(12) {
                switch pick(3) {
                case 0: lines.append(heads[pick(heads.count)])
                case 1: lines.append(pick(3) == 0 ? "" : "- line \(i)")
                default: lines.append("word \(i)")
                }
            }
            if pick(2) == 0 { lines += [vaults[pick(vaults.count)], "- SECRET", "#### Deeper", "- SECRET"] }
            let notes = lines.joined(separator: end) + (pick(2) == 0 ? end : "")
            let before = NotesSections.split(notes)
            XCTAssertEqual(bytes(before.map(\.raw).joined()), bytes(notes), "round \(round)")
            XCTAssertFalse(StoryText.playerView(of: notes).contains("SECRET"), notes)
            guard !before.isEmpty else { continue }
            let i = pick(before.count)
            guard case .success(let s) = NotesSections.save([Edit(name: NotesSections.names(before)[i], text: "NEW")], into: notes, firstNeedsVault: false) else { continue }
            let after = NotesSections.split(s.text)
            guard after.count == before.count else { return XCTFail("round \(round): \(notes)") }
            for j in after.indices where j != i { XCTAssertEqual(bytes(after[j].raw), bytes(before[j].raw), "round \(round)") }
            XCTAssertFalse(StoryText.playerView(of: s.text).contains("SECRET"), s.text)
        }
    }
}
