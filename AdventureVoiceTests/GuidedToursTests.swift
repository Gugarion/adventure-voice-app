import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class GuidedToursTests: XCTestCase {
    func testEachTriggerStartsItsTourOnceUntilAskedAgain() {
        var p = TourProgress()
        XCTAssertEqual(TourRules.tour(for: .openedTutorial, progress: p)?.id, .basics)
        XCTAssertEqual(TourRules.tour(for: .startedHosting, progress: p)?.id, .host)
        XCTAssertEqual(TourRules.tour(for: .joinedTable, progress: p)?.id, .player)

        p = TourRules.ended(.host, .skipped, in: p)
        XCTAssertNil(TourRules.tour(for: .startedHosting, progress: p), "a skipped tour doesn't come back by itself")
        p = TourRules.ended(.player, .finished, in: p)
        XCTAssertNil(TourRules.tour(for: .joinedTable, progress: p))
        XCTAssertEqual(TourRules.tour(for: .openedTutorial, progress: p)?.id, .basics, "the others are untouched")

        p = TourRules.showAgain([.host], in: p)
        XCTAssertEqual(TourRules.tour(for: .startedHosting, progress: p)?.id, .host)
        XCTAssertNil(TourRules.tour(for: .joinedTable, progress: p))
        p = TourRules.showAgain(TourID.allCases, in: p)
        XCTAssertEqual(p, TourProgress())
    }

    func testTheLibraryOffersTheTutorialUntilTheBasicsEnd() {
        XCTAssertTrue(TourRules.offersTutorial(TourProgress()))
        XCTAssertFalse(TourRules.offersTutorial(TourRules.ended(.basics, .skipped, in: TourProgress())))
        XCTAssertFalse(TourRules.offersTutorial(TourRules.ended(.basics, .finished, in: TourProgress())))
    }

    func testARunStepsForwardAndBackAndFinishes() {
        var run = TourRun(TourCatalog.host)
        XCTAssertTrue(run.isFirst)
        XCTAssertEqual(run.position, "1 of \(TourCatalog.host.steps.count)")
        run.back()
        XCTAssertTrue(run.isFirst, "back on the first step stays there")
        XCTAssertTrue(run.next())
        XCTAssertEqual(run.step.id, "invite")
        run.back()
        XCTAssertEqual(run.step.id, "welcome")
        while run.next() {}
        XCTAssertTrue(run.isLast)
        XCTAssertFalse(run.next(), "next on the last step finishes the tour")
    }

    func testAStepThatWaitsGoesOnOnlyForItsEvent() {
        var run = TourRun(TourCatalog.basics)
        while run.step.waitsFor == nil { XCTAssertTrue(run.next()) }
        XCTAssertEqual(run.step.id, "options")
        XCTAssertTrue(run.happened(.sentOwnWords))
        XCTAssertEqual(run.step.id, "options", "the wrong event changes nothing")
        XCTAssertTrue(run.happened(.pickedOption))
        XCTAssertEqual(run.step.id, "own-words")
        XCTAssertTrue(run.happened(.sentOwnWords))
        XCTAssertEqual(run.step.id, "mic")
        XCTAssertTrue(run.happened(.pickedOption), "a step with Next ignores events")
        XCTAssertEqual(run.step.id, "mic")
        run.back()
        XCTAssertEqual(run.step.id, "own-words")
        XCTAssertTrue(run.next(), "Next works on a step that waits, so nobody is stuck on it")
        XCTAssertEqual(run.step.id, "mic")
    }

    func testAMoveIsAnOptionOrOwnWords() {
        let offered = [TurnOption(letter: "A", text: "Climb over the gate"), TurnOption(letter: "B", text: "Ask Pip")]
        XCTAssertEqual(TourRules.event(forMove: "B) Ask Pip", offered: offered), .pickedOption)
        XCTAssertEqual(TourRules.event(forMove: "I knock on the gate", offered: offered), .sentOwnWords)
        XCTAssertEqual(TourRules.event(forMove: "B) Ask Pip", offered: []), .sentOwnWords)
    }

    func testTheCatalogIsWellFormed() {
        XCTAssertEqual(Set(TourCatalog.all.map(\.id)), Set(TourID.allCases), "every tour has steps")
        XCTAssertEqual(Set(TourCatalog.all.map(\.trigger)).count, TourCatalog.all.count, "one tour per trigger")
        for tour in TourCatalog.all {
            XCTAssertGreaterThanOrEqual(tour.steps.count, 3, tour.title)
            XCTAssertEqual(Set(tour.steps.map(\.id)).count, tour.steps.count, "\(tour.title): step ids are unique")
            XCTAssertNil(tour.steps.last?.waitsFor, "\(tour.title): the last step can always be closed")
            for step in tour.steps {
                let words = step.text.split(whereSeparator: \.isWhitespace).count
                XCTAssertLessThanOrEqual(words, TourCatalog.maxWords, "\(tour.title) / \(step.id) is too long for the card")
                XCTAssertLessThanOrEqual(step.title.count, 32, "\(tour.title) / \(step.id): the title fits one line")
                XCTAssertFalse(step.text.contains("—"), "the app's words don't use em-dashes")
            }
        }
        // Only the tutorial waits for the player to try something: in a real story the moment may never come.
        XCTAssertTrue(TourCatalog.host.steps.allSatisfy { $0.waitsFor == nil })
        XCTAssertTrue(TourCatalog.player.steps.allSatisfy { $0.waitsFor == nil })
    }

    func testProgressIsKeptInItsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tours-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tours.json")
        let store = TourStore(url: url)
        XCTAssertEqual(store.tour(for: .startedHosting)?.id, .host)
        store.ended(.host, .finished)
        store.ended(.basics, .skipped)

        let again = TourStore(url: url)
        XCTAssertNil(again.tour(for: .startedHosting))
        XCTAssertEqual(again.progress.ended, ["host": .finished, "basics": .skipped])
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        XCTAssertEqual((json?["ended"] as? [String: String])?["host"], "finished", "a plain object in the file")

        again.showAgain([.host])
        XCTAssertEqual(TourStore(url: url).tour(for: .startedHosting)?.id, .host)
    }
}
