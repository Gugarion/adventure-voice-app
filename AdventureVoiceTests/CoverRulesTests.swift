import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Which picture stands for a story, a chapter and a universe on Home.
final class CoverRulesTests: XCTestCase {
    private func picture(_ chapter: Int, _ turn: Int, _ file: String, shot: String? = nil, focus: [String] = [],
                         chosen: Bool = true, draft: Bool? = nil) -> Illustration {
        Illustration(chapter: chapter, turn: turn, scene: "A quay at dusk", cast: focus, place: nil, shot: shot, focus: focus,
                     file: file, backend: "test", chosen: chosen, draft: draft)
    }

    func testAStorysCoverIsWhereItIsNow() {
        let all = [picture(2, 1, "late.jpg"), picture(1, 4, "early.jpg"), picture(2, 3, "waiting.jpg", chosen: false, draft: true)]
        XCTAssertEqual(CoverRules.story(all)?.file, "late.jpg", "a draft never counts")
        XCTAssertEqual(CoverRules.story(all) { $0.chapter == 1 }?.file, "early.jpg", "a picture they may not see never counts")
        XCTAssertNil(CoverRules.story([]))
    }

    func testAChaptersCoverPrefersAWidePictureWithPeople() {
        let all = [picture(1, 1, "wide.jpg", shot: "wide", focus: ["mira"]), picture(1, 2, "close.jpg", shot: "close", focus: ["mira"]),
                   picture(1, 3, "empty.jpg", shot: "wide"), picture(2, 1, "next.jpg", shot: "wide", focus: ["mira"])]
        XCTAssertEqual(CoverRules.chapter(1, of: all)?.file, "wide.jpg")
        XCTAssertEqual(CoverRules.chapter(1, of: Array(all.dropFirst()))?.file, "close.jpg")
        XCTAssertEqual(CoverRules.chapter(1, of: [all[2], all[3]])?.file, "empty.jpg")
        XCTAssertNil(CoverRules.chapter(3, of: all))
    }

    func testOnlyFinishedChaptersHaveCovers() {
        XCTAssertEqual(CoverRules.finished(chapter: 1, complete: false), [])
        XCTAssertEqual(CoverRules.finished(chapter: 1, complete: true), [1])
        XCTAssertEqual(CoverRules.finished(chapter: 4, complete: false), [1, 2, 3])
    }

    func testAUniversesCoverIsAPlaceTheTableKnows() {
        var person = VisualEntry(key: "mira", kind: "character", name: "Mira", look: "Tall")
        person.referenceImage = "mira.jpg"
        var sheet = VisualEntry(key: "gate", kind: "place", name: "Salt Gate", look: "White stone")
        sheet.referenceImage = "gate-sheet.jpg"
        sheet.sheet = true
        var photo = VisualEntry(key: "house", kind: "place", name: "Old House", look: "Brick")
        photo.referenceImage = "house.jpg"
        photo.photo = "photo.jpg"
        var hidden = VisualEntry(key: "vault", kind: "place", name: "Sunken Vault", look: "Green water")
        hidden.referenceImage = "vault.jpg"
        var quay = VisualEntry(key: "quay", kind: "place", name: "Lantern Quay", look: "Lamps")
        quay.referenceImage = "quay.jpg"
        let looks = [person, sheet, photo, hidden, quay]
        XCTAssertEqual(CoverRules.place(looks) { $0.key != "vault" }, "quay.jpg")
        XCTAssertNil(CoverRules.place([person, sheet, photo]))

        let world = World(entries: [WorldEntry(id: "vault", kind: .place, name: "Sunken Vault"),
                                    WorldEntry(id: "quay", kind: .place, name: "Lantern Quay")])
        XCTAssertTrue(CoverRules.isOpen(quay, in: world, seen: ["quay"]))
        XCTAssertFalse(CoverRules.isOpen(hidden, in: world, seen: ["quay"]))
        XCTAssertFalse(CoverRules.isOpen(sheet, in: world, seen: ["quay"]), "a place the world has no entry for isn't known to be open")
    }

    func testStatusLines() {
        XCTAssertEqual(LibraryRules.status(place: "Chapter 3", friends: 0, movesWaiting: 0, inLobby: false), "Chapter 3")
        XCTAssertEqual(LibraryRules.status(place: "Chapter 3", friends: 2, movesWaiting: 1, inLobby: false),
                       "Chapter 3 · 2 friends · 1 move waiting")
        XCTAssertEqual(LibraryRules.status(place: "Chapter 1", friends: 2, movesWaiting: 0, inLobby: true), "Waiting for your friends")
        XCTAssertEqual(LibraryRules.count(stories: 1), "1 story")
        XCTAssertEqual(LibraryRules.count(stories: 4), "4 stories")
    }

    func testWhereThingsStandIsTheNarratorsLastSentence() {
        XCTAssertEqual(SpeechLines.lastNarrated("The gate opens. **Snow** blows in.\n\nWhat do you do?", speech: []), "Snow blows in.")
        XCTAssertEqual(SpeechLines.lastNarrated("The lamp dies.\n\n- Take the stairs.\n- Wait here.", speech: []), "The lamp dies.")
        let body = "The bell rings. Come with me."
        let said = SpeechMark(key: "mira", start: 16, length: 13)
        XCTAssertEqual(SpeechLines.lastNarrated(body, speech: [said]), "The bell rings.", "nobody's speech stands for the story")
        XCTAssertEqual(SpeechLines.lastNarrated("The bell rings. \"Stay here. The king is dead. Go.\"", speech: []), "The bell rings.",
                       "a sentence in the middle of a quote is still speech")
        XCTAssertNil(SpeechLines.lastNarrated("What now?", speech: []))
        XCTAssertNil(SpeechLines.lastNarrated("", speech: []))
    }
}
