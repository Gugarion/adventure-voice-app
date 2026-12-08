import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class TutorialStoryTests: XCTestCase {
    func testEveryOptionLeadsToAScene() {
        for scene in TutorialStory.scenes {
            for o in scene.options {
                XCTAssertNotNil(TutorialStory.scene(o.next), "\(scene.id) \(o.letter) leads nowhere")
            }
            if !scene.options.isEmpty {
                XCTAssertEqual(scene.options.map(\.letter), ["A", "B", "C"], "\(scene.id): three options, as a real DM writes")
            }
        }
        XCTAssertNotNil(TutorialStory.scene(TutorialStory.start))
        XCTAssertTrue(TutorialStory.scenes.contains { $0.options.isEmpty }, "the story has an end")
    }

    func testTurnsReadLikeARealDMs() {
        let opening = TurnParser.parse(TutorialStory.opening)
        XCTAssertEqual(opening.options.map(\.letter), ["A", "B", "C"])
        XCTAssertEqual(opening.options.first?.text, "Climb over the gate")
        XCTAssertNil(opening.scene, "no scene line: the tutorial draws no pictures")
        XCTAssertFalse(opening.body.contains("A) "))
        for scene in TutorialStory.scenes {
            XCTAssertFalse(scene.text.contains("[["), "\(scene.id): no hidden notes")
            XCTAssertFalse(scene.text.contains("—"), "\(scene.id): no em-dashes")
        }
    }

    func testMovesPickOptionsByTapLetterOrVoice() throws {
        let gate = try XCTUnwrap(TutorialStory.scene("gate"))
        XCTAssertEqual(TutorialStory.picked("B) Ask Pip what could stop a tree", in: gate)?.letter, "B")
        XCTAssertEqual(TutorialStory.picked("c", in: gate)?.letter, "C")
        XCTAssertEqual(TutorialStory.picked("Option A.", in: gate)?.letter, "A")
        XCTAssertNil(TutorialStory.picked("I sing to the trees", in: gate))
        XCTAssertNil(TutorialStory.picked("A lantern would help", in: gate), "a word starting with a letter isn't a pick")
    }

    func testOwnWordsKeepTheSceneAndItsOptions() {
        let reply = TutorialStory.reply(after: ["I sing to the trees"])
        XCTAssertTrue(reply.hasPrefix("[In a real story"))
        XCTAssertEqual(TurnParser.parse(reply).options, TurnParser.parse(TutorialStory.opening).options)
    }

    func testAWholePlayThrough() {
        XCTAssertEqual(TutorialStory.reply(after: []), TutorialStory.opening)
        let second = TutorialStory.reply(after: ["A) Climb over the gate"])
        XCTAssertTrue(second.hasPrefix("You haul yourself up"))
        XCTAssertEqual(TurnParser.parse(second).options.first?.text, "Wind the tree with your key")
        let end = TutorialStory.reply(after: ["A) Climb over the gate", "hello?", "C", "B"])
        XCTAssertTrue(end.contains("Your first adventure is done."))
        XCTAssertTrue(TurnParser.parse(end).options.isEmpty)
        let after = TutorialStory.reply(after: ["A", "A", "A", "anything"])
        XCTAssertTrue(after.hasPrefix("[The tutorial story is over."))
    }

    // MARK: The scripted DM

    func testTheScriptedDMReplaysTheConversation() async throws {
        let dm = TutorialDM(pace: 0)
        var streamed = ""
        let first = try await dm.stream(DMRequest(instructions: .none, messages: [.table("Begin Chapter 1.")])) { streamed += $0 }
        XCTAssertEqual(first.text, TutorialStory.opening)
        XCTAssertEqual(streamed, first.text, "the pieces add up to the reply")
        XCTAssertEqual(first.stop, .finished)
        XCTAssertTrue(first.message.toolCalls.isEmpty)

        let messages: [DMMessage] = [
            .table("Begin Chapter 1."), first.message,
            DMMessage(.table, [.text("[[app]] a hidden note"), .said("B) Ask Pip what could stop a tree", by: nil)]),
        ]
        let second = try await dm.stream(DMRequest(instructions: .none, messages: messages)) { _ in }
        XCTAssertTrue(second.text.hasPrefix("{pip|thoughtful}"))
        XCTAssertEqual(TutorialDM.moves(messages), ["B) Ask Pip what could stop a tree"])
    }

    func testTheQuestionsDMSaysItCantAnswer() async throws {
        let asker = TutorialDM(job: .questions, pace: 0)
        let reply = try await asker.answer(.none, "Who is Pip?")
        XCTAssertEqual(reply, TutorialDM.questionsNote)
        XCTAssertEqual(asker.info.provider, TutorialDM.provider)
    }
}
