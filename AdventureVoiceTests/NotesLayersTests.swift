import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A universe's notes in two layers: what came with its file and what was written while playing. Every universe here
/// is made up.
final class NotesLayersTests: XCTestCase {
    private let began = """
    # The Hollow Fen

    ## Places
    A mill on the water.

    ## People
    Orla grinds the grain.

    ## Universe Vault
    The mill is hungry.

    """

    /// The same notes in the file's next update: the places are new, the people as they were, and a section more.
    private let ours = """
    # The Hollow Fen

    ## Places
    A mill and a ferry on the water.

    ## People
    Orla grinds the grain.

    ## Weather
    Fog until noon.

    ## Universe Vault
    The mill is hungry, and so is the ferry.

    """

    private func reading(_ own: String, _ ours: String? = nil, began: String? = nil, legacy: Bool = false) -> String {
        NotesLayers.reading(own: own, began: legacy ? nil : began ?? self.began, ours: ours ?? self.ours)
    }

    /// What `text` says under a heading; nil when it has no such section.
    private func body(_ name: String, in text: String) -> String? {
        NotesSections.split(text).first { $0.name == name }?.body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func names(_ text: String) -> [String] {
        NotesSections.split(text).filter { $0.kind == .section }.map(\.name)
    }

    private func shown(_ text: String) -> String { NotesSections.withoutVaults(text) }

    // MARK: What the DM reads

    func testNotesNobodyTouchedAreTheFiles() {
        XCTAssertEqual(reading(began), ours, "the update's, to the letter")
        XCTAssertEqual(reading("", began: ""), ours, "a universe whose first file had none")
    }

    func testAStoryThatWasNotUpdatedReadsTheSameNotes() {
        let own = began.replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill.") + "\n\n## Odds\nand ends"
        XCTAssertEqual(reading(own, began), own, "to the letter")
        XCTAssertEqual(NotesLayers.reading(own: own, began: began, ours: nil), own, "a story without the file's notes")
        XCTAssertEqual(reading(own, "  \n"), own, "an update without notes takes none away")
        XCTAssertEqual(NotesLayers.reading(own: own, began: nil, ours: nil), own)
    }

    func testASectionPlayChangedStaysPlays() {
        let own = began.replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill.")
        let text = reading(own)
        XCTAssertEqual(body("People", in: text), "Orla sold the mill.")
        XCTAssertEqual(body("Places", in: text), "A mill and a ferry on the water.", "the update's")
        XCTAssertEqual(body("Weather", in: text), "Fog until noon.", "new in the update")
        XCTAssertEqual(body("Universe Vault", in: text), "The mill is hungry, and so is the ferry.")
        XCTAssertEqual(names(text), ["Places", "People", "Weather", "Universe Vault"])
    }

    /// Both changed the same section: what was played counts.
    func testPlayWinsOverTheUpdate() {
        let own = began.replacingOccurrences(of: "A mill on the water.", with: "The mill burned down.")
        XCTAssertEqual(body("Places", in: reading(own)), "The mill burned down.")
    }

    func testASectionPlayAddedStandsBeforeTheVault() {
        let own = began.replacingOccurrences(of: "## Universe Vault", with: "## Debts\nKit owes Orla a boat.\n\n## Universe Vault")
        let text = reading(own)
        XCTAssertEqual(names(text), ["Places", "People", "Weather", "Debts", "Universe Vault"])
        XCTAssertEqual(body("Debts", in: text), "Kit owes Orla a boat.")
        XCTAssertTrue(shown(text).contains("Kit owes Orla a boat."))
    }

    func testASectionPlayTookOutStaysOut() {
        let own = began.replacingOccurrences(of: "## People\nOrla grinds the grain.\n\n", with: "")
        XCTAssertEqual(names(reading(own)), ["Places", "Weather", "Universe Vault"])
    }

    /// What the update no longer has goes, unless play wrote in it.
    func testASectionTheUpdateTookOut() {
        let without = ours.replacingOccurrences(of: "## People\nOrla grinds the grain.\n\n", with: "")
        let debts = "## Debts\nKit owes Orla a boat.\n\n"
        let own = began.replacingOccurrences(of: "## Universe Vault", with: debts + "## Universe Vault")
        XCTAssertEqual(names(reading(own, without)), ["Places", "Weather", "Debts", "Universe Vault"])
        let changed = began.replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill.")
        XCTAssertEqual(names(reading(changed, without)), ["Places", "Weather", "People", "Universe Vault"])
    }

    func testTheOpeningAndTheTitleAreLayeredToo() {
        let own = began.replacingOccurrences(of: "# The Hollow Fen", with: "# The Hollow Fen\nWe say Fenn.")
            .replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill.")
        let text = reading(own)
        XCTAssertTrue(text.hasPrefix("# The Hollow Fen\nWe say Fenn."))
        XCTAssertEqual(body("Places", in: text), "A mill and a ferry on the water.")
    }

    /// Two sections of one name are told apart by their order.
    func testTwoSectionsOfOneName() {
        let first = "## Rumour\nA bell.\n\n## Rumour\nA light.\n", second = "## Rumour\nA bell.\n\n## Rumour\nA light on the water.\n"
        let own = first.replacingOccurrences(of: "A bell.", with: "A cracked bell.")
        XCTAssertEqual(NotesLayers.reading(own: own, began: first, ours: second),
                       "## Rumour\nA cracked bell.\n\n## Rumour\nA light on the water.\n")
    }

    /// A universe from before the two layers: nobody knows what was written while playing, so all of it counts as that.
    func testNotesFromBeforeTheLayersAllCountAsPlays() {
        let text = reading(began, legacy: true)
        XCTAssertEqual(body("Places", in: text), "A mill on the water.")
        XCTAssertEqual(body("Universe Vault", in: text), "The mill is hungry.")
        XCTAssertEqual(body("Weather", in: text), "Fog until noon.", "what's new in the update is added")
    }

    // MARK: Nothing hidden shows

    /// The storyteller hid something behind a Vault heading of its own: it stays behind the update's.
    func testWhatPlayHidStaysHidden() {
        let secret = "The ferryman is the miller."
        for own in [began + "\n## DM Vault\n" + secret + "\n", began + "\n" + secret + "\n",
                    began.replacingOccurrences(of: "The mill is hungry.", with: secret)] {
            let text = reading(own)
            XCTAssertTrue(text.contains(secret))
            XCTAssertFalse(shown(text).contains(secret))
            XCTAssertFalse(shown(text).contains("hungry"))
        }
    }

    func testAnUpdateWithoutAVaultKeepsPlaysHidden() {
        let open = "# The Hollow Fen\n\n## Places\nA mill and a ferry on the water.\n"
        let own = began.replacingOccurrences(of: "The mill is hungry.", with: "The mill is asleep.")
        let text = reading(own, open)
        XCTAssertTrue(text.contains("The mill is asleep."))
        XCTAssertFalse(shown(text).contains("asleep"))
        XCTAssertEqual(body("Places", in: text), "A mill and a ferry on the water.")
    }

    /// Whatever play did, no line comes into view that neither text showed.
    func testNoMixShowsAHiddenLine() {
        let edits: [(String, String)] = [("## Universe Vault\n", ""), ("## Universe Vault", "# Universe Vault"), ("## ", "# "), ("## ", ""),
                                         ("## People", "**People**"), ("# The Hollow Fen\n", ""), ("## Places", "## DM Vault\nHush.\n\n## Places")]
        let hidden = ["The mill is hungry, and so is the ferry.", "Hush."]
        for (from, to) in edits {
            for (own, new) in [(began.replacingOccurrences(of: from, with: to), ours), (began, ours.replacingOccurrences(of: from, with: to))] {
                for text in [reading(own + "\nMore.\n", new), reading(own, new), reading(own, new, legacy: true)] {
                    for line in hidden where !shown(own).contains(line) && !shown(new).contains(line) {
                        XCTAssertFalse(shown(text).contains(line), "\(from) as \(to)")
                    }
                }
            }
        }
    }

    /// Notes with headings and notes without: nothing play wrote is lost, and nothing hidden shows.
    func testNotesWithoutHeadings() {
        let text = reading("Places\n\nThe mill burned down.\n\nOrla left.")
        XCTAssertTrue(text.contains("The mill burned down."))
        XCTAssertTrue(text.contains("Orla left."))
        XCTAssertFalse(shown(text).contains("hungry"))
    }

    func testWindowsLineBreaks() {
        func windows(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: "\r\n") }
        let own = windows(began).replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill.")
        let text = reading(own, windows(ours), began: windows(began))
        XCTAssertEqual(names(text), ["Places", "People", "Weather", "Universe Vault"])
        XCTAssertEqual(body("People", in: text), "Orla sold the mill.")
        XCTAssertFalse(shown(text).contains("hungry"))
    }

    // MARK: A save

    private func saved(_ name: String, _ body: String, new: Bool = false, vault: Bool = false, into notes: String,
                       line: UInt = #line) -> String {
        var fields: [String: JSON] = ["name": .string(name), "text": .string(body)]
        if new { fields["new"] = .bool(true) }
        let section: JSON = .object(fields)
        switch NotesSections.save([section], into: notes, firstNeedsVault: vault) {
        case .success(let s): return s.text
        case .failure(let r):
            XCTFail(r.text, line: line)
            return notes
        }
    }

    /// One section saved after an update: it alone becomes play's, and the next update still reaches the others.
    func testASavePutsOnlyItsOwnSectionIn() {
        let read = reading(began)
        let after = saved("People", "Orla sold the mill.", into: read)
        let own = NotesLayers.saving(after, own: began, began: began, ours: ours)
        XCTAssertEqual(own, began.replacingOccurrences(of: "Orla grinds the grain.", with: "Orla sold the mill."))
        XCTAssertEqual(reading(own), after, "the next turn finds what was saved")
        let later = ours.replacingOccurrences(of: "Fog until noon.", with: "Rain.")
        XCTAssertEqual(body("Weather", in: reading(own, later)), "Rain.")
        XCTAssertEqual(body("People", in: reading(own, later)), "Orla sold the mill.")
    }

    func testASaveOfASectionOnlyTheUpdateHas() {
        let after = saved("Weather", "Snow.", into: reading(began))
        let own = NotesLayers.saving(after, own: began, began: began, ours: ours)
        XCTAssertEqual(names(own), ["Places", "People", "Weather", "Universe Vault"])
        XCTAssertEqual(body("Places", in: own), "A mill on the water.", "the update's words aren't play's")
        XCTAssertEqual(reading(own), after)
    }

    func testASaveOfTheVault() {
        let after = saved("Universe Vault", "The mill sleeps.", into: reading(began))
        let own = NotesLayers.saving(after, own: began, began: began, ours: ours)
        XCTAssertEqual(body("Universe Vault", in: own), "The mill sleeps.")
        XCTAssertFalse(shown(own).contains("sleeps"))
        XCTAssertEqual(reading(own), after)
    }

    func testANewSectionSaved() {
        let after = saved("Debts", "Kit owes Orla a boat.", new: true, into: reading(began))
        let own = NotesLayers.saving(after, own: began, began: began, ours: ours)
        XCTAssertEqual(names(own), ["Places", "People", "Debts", "Universe Vault"])
        XCTAssertEqual(body("Debts", in: reading(own)), "Kit owes Orla a boat.")
        XCTAssertTrue(shown(reading(own)).contains("Kit owes Orla a boat."))
    }

    /// Without an update nothing changes in how a save goes in.
    func testASaveWithoutAnUpdateIsTheSaveItself() {
        let after = saved("People", "Orla sold the mill.", into: began)
        XCTAssertEqual(NotesLayers.saving(after, own: began, began: began, ours: began), after)
        XCTAssertEqual(NotesLayers.saving(after, own: began, began: nil, ours: nil), after)
    }

    /// The first notes of a universe whose file had none for this story to begin with.
    func testTheFirstSaveIntoEmptyNotes() {
        let after = saved("People", "Orla sold the mill.", into: ours)
        let own = NotesLayers.saving(after, own: "", began: "", ours: ours)
        XCTAssertEqual(NotesLayers.reading(own: own, began: "", ours: ours), after)
    }

    func testAStepBackTakesOutOnlyItsOwnWriting() {
        let before = "## Places\nA mill.\n\n## People\nOrla mends nets.\n\n## Universe Vault\nHidden.\n"
        let after = before.replacingOccurrences(of: "A mill.", with: "A burnt mill.")
            .replacingOccurrences(of: "## Universe Vault", with: "## Fires\nOne.\n\n## Universe Vault")
        XCTAssertEqual(NotesLayers.takingBack(after, wrote: after, over: before), before)
        let now = after.replacingOccurrences(of: "Orla mends nets.", with: "Orla left town.")
        XCTAssertEqual(NotesLayers.takingBack(now, wrote: after, over: before),
                       before.replacingOccurrences(of: "Orla mends nets.", with: "Orla left town."), "another story wrote this since")
        let burnt = after.replacingOccurrences(of: "A burnt mill.", with: "Ashes.")
        XCTAssertTrue(NotesLayers.takingBack(burnt, wrote: after, over: before).contains("Ashes."))
    }

    /// A save the layers can't tell apart: the whole text becomes play's, and reads back as it was saved.
    func testASaveThatWouldNotReadBackIsKeptWhole() {
        let read = reading(began)
        let after = read.replacingOccurrences(of: "## People\nOrla grinds the grain.\n\n", with: "")
        let own = NotesLayers.saving(after, own: began, began: began, ours: ours)
        XCTAssertEqual(own, after, "a section taken out")
        XCTAssertEqual(names(reading(own)), ["Places", "Weather", "Universe Vault"])
    }
}
