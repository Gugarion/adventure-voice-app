import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The kingdom tutorial's script (Core/KingdomTutorial.swift): every choice leads somewhere, every tool call is one a
/// real DM has, and the scripted reviewer only finds what is still written badly.
final class KingdomTutorialTests: XCTestCase {
    let script = KingdomTutorial.script

    func testEveryChoiceLeadsToAScene() {
        for scene in script.scenes {
            for o in scene.options {
                XCTAssertNotNil(script.scene(o.next), "\(scene.id) \(o.letter) leads nowhere")
            }
        }
        XCTAssertNotNil(script.scene(script.start))
        XCTAssertTrue(script.scenes.contains { $0.options.isEmpty }, "the story has an end")
    }

    func testEveryTurnHasTheUsualShape() {
        for scene in script.scenes where !scene.options.isEmpty {
            let parsed = TurnParser.parse(TutorialStory.turn(scene.text, options: scene.options))
            XCTAssertEqual(parsed.options.map(\.letter), ["A", "B", "C"], scene.id)
        }
    }

    func testEveryToolCallIsARealToolWithItsInput() {
        let names: Set<String> = [LookTools.saveLooks, LookTools.changeLook, LookTools.setClock, WorldTool.name]
        let calls = script.scenes.flatMap { $0.tools + $0.options.flatMap(\.tools) }
        XCTAssertFalse(calls.isEmpty)
        for c in calls {
            XCTAssertTrue(names.contains(c.name), c.name)
            switch c.name {
            case WorldTool.name:
                let read = DMToolRules.worldPatches(c.input)
                XCTAssertEqual(read?.problems, [], "\(c.input)")
            case LookTools.changeLook:
                XCTAssertNotNil(c.input["key"]?.stringValue)
            default: break
            }
        }
    }

    func testTheRepliesComeWithTheirToolCalls() {
        let opening = script.reply(after: [])
        XCTAssertEqual(opening.tools.first?.name, LookTools.saveLooks, "the art style first")
        let realm = script.reply(after: ["A"])
        XCTAssertTrue(realm.tools.contains { $0.name == WorldTool.name })
        let ownWords = script.reply(after: ["A", "I build a tower"])
        XCTAssertTrue(ownWords.tools.isEmpty, "own words change nothing in the tutorial")
        // A house choice saves its own sigil before the castle scene's tools.
        let house = script.reply(after: ["A", "A", "A", "B"])
        XCTAssertEqual(house.tools.first?.input["entries"]?.arrayValue?.first?["key"]?.stringValue, KingdomTutorial.yoursSigil)
    }

    func testTheScriptedReviewerFindsOnlyWhatIsStillWrittenBadly() {
        let all = KingdomTutorial.review("\(KingdomTutorial.armsLook) ... an antlered crown of gold ... a red cloak over the house surcoat")
        XCTAssertEqual(JSON.parse(all)?["items"]?.arrayValue?.count, 3)
        let fixed = KingdomTutorial.review("\(KingdomTutorial.armsFixed) \(KingdomTutorial.kingFixed) \(KingdomTutorial.knightFixed)")
        XCTAssertEqual(JSON.parse(fixed)?["items"]?.arrayValue?.count, 0)
    }

    func testTourCardsStayShort() {
        XCTAssertLessThanOrEqual(TourCatalog.kingdom.steps.map { $0.text.split(separator: " ").count }.max() ?? 0, TourCatalog.maxWords)
    }
}
