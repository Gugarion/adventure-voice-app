import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Where session zero ends and Chapter 1 begins. Everything here is made up for the tests.
final class SessionZeroTests: XCTestCase {
    private let question = DMMessage(.dm, [.text("[What kind of story?\n\nA) Mystery\nB) War\nC) Romance]")])
    private let scene = "The bell tolls.\n\nA) Run\nB) Hide\nC) Pray\n[[scene: a bell tower | cast: | place: tower]]"
    private func save(_ id: String = "s1") -> DMPart { .toolCall(DMToolCall(id: id, name: "save_bible", input: ["sections": [["name": "DM Vault", "text": "B"]]])) }

    func testOnlyChapterOneOfANewStory() {
        XCTAssertEqual(SessionZero.state(chapter: 2, messages: [.table("Begin Chapter 2"), question], bibleWasEmpty: true), .none)
        XCTAssertEqual(SessionZero.state(chapter: 1, messages: [.table("Begin Chapter 1"), question], bibleWasEmpty: false), .none)
        XCTAssertEqual(SessionZero.state(chapter: 1, messages: [], bibleWasEmpty: true), .running)
        XCTAssertEqual(SessionZero.state(chapter: 1, messages: [.table("Begin Chapter 1"), question], bibleWasEmpty: true), .running)
    }

    func testTheStoryBeginsAtTheFirstBibleSave() {
        let other = DMPart.toolCall(DMToolCall(id: "t", name: TableRules.toolName, input: [:]))
        let messages: [DMMessage] = [.table("Begin Chapter 1"), question, .table("A) Mystery"),
                                     DMMessage(.dm, [.text("[Here we go.]"), other, save()]),
                                     DMMessage(.table, [.toolResult(DMToolResult(callID: "s1", text: "Saved"))]),
                                     DMMessage(.dm, [.text(scene)])]
        let state = SessionZero.state(chapter: 1, messages: messages, bibleWasEmpty: true)
        XCTAssertEqual(state, .ended(SessionZero.Start(message: 3, part: 3)))
        XCTAssertTrue(SessionZero.isSetup(message: 3, part: 0, in: state))
        XCTAssertTrue(SessionZero.isSetup(message: 3, part: 2, in: state))
        XCTAssertFalse(SessionZero.isSetup(message: 4, part: 0, in: state))
        XCTAssertFalse(SessionZero.isSetup(message: 0, part: 0, in: .none))
        XCTAssertTrue(SessionZero.isSetup(message: 9, part: 0, in: .running))
    }

    func testOrAtItsFirstSceneIfItNeverSaved() {
        let messages: [DMMessage] = [.table("Begin Chapter 1"), question, .table("A) Mystery"),
                                     DMMessage(.dm, [.text("[Here we go.]"), .text(scene)]), DMMessage(.dm, [save()])]
        XCTAssertEqual(SessionZero.state(chapter: 1, messages: messages, bibleWasEmpty: true), .ended(SessionZero.Start(message: 3, part: 1)))
    }

    func testTheHighlightsSkipTheSetupVotes() {
        let state = SessionZero.State.ended(SessionZero.Start(message: 6, part: 1))
        let log = [TableEvent(chapter: 1, turn: 2, kind: .vote, player: nil, text: "genre"),
                   TableEvent(chapter: 1, turn: 6, kind: .vote, player: nil, text: "tone"),
                   TableEvent(chapter: 1, turn: 9, kind: .vote, player: nil, text: "A")]
        XCTAssertEqual(SessionZero.chapterEvents(log, chapter: 1, state: state).map(\.text), ["A"])
        XCTAssertTrue(SessionZero.chapterEvents(log, chapter: 1, state: .running).isEmpty)
        XCTAssertEqual(SessionZero.chapterEvents(log, chapter: 1, state: .none).count, 3)
    }

    func testLabel() {
        XCTAssertEqual(SessionZero.label(chapter: 1, complete: false, setup: true), "Session zero")
        XCTAssertEqual(SessionZero.label(chapter: 1, complete: false, setup: false), "Chapter 1")
        XCTAssertEqual(SessionZero.label(chapter: 4, complete: true, setup: true), "Chapter 4 complete")
    }
}
