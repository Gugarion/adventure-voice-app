import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The checks on a finished sheet: what counts as an uneven background, what happens to a sheet that fails, and how
/// long a failure is remembered.
final class PictureCheckRulesTests: XCTestCase {
    private let w = 300, h = 200

    /// A picture in one colour, with another painted over parts of it (in pixels, across and down).
    private func picture(_ areas: [(Range<Int>, Range<Int>)] = [], _ colour: [UInt8] = [90, 40, 30],
                         on ground: [UInt8] = [240, 238, 235]) -> [UInt8] {
        var p = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let spot = areas.contains { $0.0.contains(x) && $0.1.contains(y) } ? colour : ground
                for c in 0..<3 { p[(y * w + x) * 4 + c] = spot[c] }
            }
        }
        return p
    }

    private func share(_ p: [UInt8]) -> Double { PictureCheckRules.unevenness(p, width: w, height: h) }

    // MARK: The background

    func testAPlainBackgroundPasses() {
        XCTAssertEqual(share(picture()), 0)
        XCTAssertEqual(share(picture(on: [20, 20, 24])), 0, "dark is as plain as light")
        XCTAssertEqual(share(picture([(40..<90, 20..<200), (120..<170, 20..<200), (210..<260, 20..<200)])), 0, "figures stand in the middle")
    }

    func testAShadeAndTheFloorAtTheFeetPass() {
        XCTAssertEqual(share(picture([(0..<150, 0..<200)], [214, 212, 209])), 0, "a soft shade on one half")
        XCTAssertEqual(share(picture([(0..<300, 162..<200)], [120, 118, 115])), 0, "a shadow on the lowest fifth")
        let hat = share(picture([(130..<160, 0..<40)]))
        XCTAssertGreaterThan(hat, 0)
        XCTAssertFalse(PictureCheckRules.isUneven(hat), "a hat that touches the top edge")
    }

    func testAPaintedSceneBehindTheFigureFails() {
        XCTAssertTrue(PictureCheckRules.isUneven(share(picture([(0..<300, 0..<60)], [90, 130, 180]))), "sky above, ground below")
        XCTAssertTrue(PictureCheckRules.isUneven(share(picture([(150..<300, 0..<200)], [60, 60, 70]))), "a dark panel behind one half")
    }

    func testWhereTheLineIsDrawn() {
        let ground: [UInt8] = [200, 200, 200]
        func half(_ v: UInt8) -> Double { share(picture([(0..<100, 0..<200)], [v, v, v], on: ground)) }
        XCTAssertEqual(half(164), 0, "a shade of 36 is still the same background")
        XCTAssertGreaterThan(half(163), 0, "one more isn't")
        XCTAssertFalse(PictureCheckRules.isUneven(PictureCheckRules.unevenLimit), "a sheet right on the limit passes")
        XCTAssertFalse(PictureCheckRules.isUneven(0.193), "the least plain of the good sheets")
        XCTAssertTrue(PictureCheckRules.isUneven(0.243), "a painted forge")
    }

    func testAPictureTooSmallToReadPasses() {
        XCTAssertEqual(PictureCheckRules.unevenness([], width: 300, height: 200), 0)
        XCTAssertEqual(PictureCheckRules.unevenness([UInt8](repeating: 9, count: 100 * 50 * 4), width: 100, height: 50), 0)
    }

    // MARK: What happens to a sheet that fails

    func testAFailedPictureIsPaintedAgainTwice() {
        func after(_ done: Int, writing: Bool = false, uneven: Bool = false, plate: Bool = false) -> PictureCheckRules.Outcome {
            PictureCheckRules.outcome(writing: writing, uneven: uneven, done: done, plate: plate)
        }
        for done in 0...2 { XCTAssertEqual(after(done), .keep, "nothing wrong with it") }
        for done in 0...1 {
            XCTAssertEqual(after(done, writing: true), .repaint)
            XCTAssertEqual(after(done, uneven: true), .repaint)
            XCTAssertEqual(after(done, writing: true, uneven: true, plate: true), .repaint)
        }
        XCTAssertEqual(after(2, writing: true), .keep, "a sheet stays, writing and all")
        XCTAssertEqual(after(2, writing: true, plate: true), .drop)
        XCTAssertEqual(after(2, uneven: true), .giveUp)
        XCTAssertEqual(after(2, uneven: true, plate: true), .giveUp, "a creature's turnaround is its sheet")
        XCTAssertEqual(after(2, writing: true, uneven: true), .giveUp)
    }

    /// A sheet whose background was edited is used once that's plain: painted anew it would get its scenery back.
    func testAnEditedSheetIsCheckedAgain() {
        func after(_ done: Int, writing: Bool = false, uneven: Bool = false) -> PictureCheckRules.Outcome {
            PictureCheckRules.outcome(writing: writing, uneven: uneven, done: done, plate: false, mended: true)
        }
        XCTAssertEqual(after(1), .keep)
        XCTAssertEqual(after(1, writing: true), .keep)
        XCTAssertEqual(after(1, uneven: true), .repaint, "edited once more")
        XCTAssertEqual(after(2, uneven: true), .giveUp)
        // A plate with writing is never used, edited or not.
        XCTAssertEqual(PictureCheckRules.outcome(writing: true, uneven: false, done: 1, plate: true, mended: true), .repaint)
        XCTAssertEqual(PictureCheckRules.outcome(writing: true, uneven: false, done: 2, plate: true, mended: true), .drop)
        XCTAssertEqual(PictureCheckRules.outcome(writing: false, uneven: false, done: 1, plate: true, mended: true), .keep)
    }

    func testTheTryIsNamed() {
        XCTAssertNil(PictureCheckRules.tryName(repaints: nil))
        XCTAssertNil(PictureCheckRules.tryName(repaints: 0))
        XCTAssertEqual(PictureCheckRules.tryName(repaints: 1), "2nd try")
        XCTAssertEqual(PictureCheckRules.tryName(repaints: 2), "3rd try")
    }

    func testAnotherTryIsTheSamePictureAsANewJob() {
        var job = PendingArt(key: "wren", look: "a small girl")
        job.layer = "fever"
        job.plate = .turnaround
        job.viewLabel = "gate"
        job.fromPicture = "photo.png"
        job.paintedFrom = "mark"
        job.promptID = "p1"
        job.sent = Date()
        let again = job.again()
        XCTAssertNotEqual(again.id, job.id)
        XCTAssertNotEqual(again.tag, job.tag, "its file on the PC gets its own name")
        XCTAssertNil(again.promptID)
        XCTAssertNil(again.sent)
        XCTAssertEqual(again.key, "wren")
        XCTAssertEqual(again.look, "a small girl")
        XCTAssertEqual(again.layer, "fever")
        XCTAssertEqual(again.plate, .turnaround)
        XCTAssertEqual(again.viewLabel, "gate")
        XCTAssertEqual(again.fromPicture, "photo.png")
        XCTAssertEqual(again.paintedFrom, "mark")
        XCTAssertEqual(again.repaints, 1)
        XCTAssertEqual(again.again().repaints, 2)
    }

    /// A list saved by an earlier build still loads, with the count it kept under another name left out.
    func testAPictureSavedByAnEarlierBuildStillLoads() throws {
        var job = PendingArt(key: "wren", look: "a small girl")
        job.repaints = 1
        job.paintedFrom = "mark"
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as? [String: Any])
        saved["repaints"] = nil
        saved["paintedFrom"] = nil
        saved["textRepaints"] = 1
        let old = try JSONDecoder().decode(PendingArt.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertEqual(old.id, job.id)
        XCTAssertEqual(old.key, "wren")
        XCTAssertNil(old.repaints)
        XCTAssertNil(old.paintedFrom)
    }

    // MARK: Remembering a sheet that was given up

    func testAFailureCountsUntilSomethingItWasPaintedFromChanges() {
        let failed = FailedSheet(key: "wren", look: "a small girl", style: "ink", picture: "old.png")
        XCTAssertTrue(failed.holds(look: "a small girl", style: "ink", picture: "old.png"))
        XCTAssertFalse(failed.holds(look: "a tall girl", style: "ink", picture: "old.png"))
        XCTAssertFalse(failed.holds(look: "a small girl", style: "oils", picture: "old.png"))
        XCTAssertFalse(failed.holds(look: "a small girl", style: "ink", picture: "new.png"))
        XCTAssertFalse(failed.holds(look: "a small girl", style: "ink", picture: nil))
    }

    func testFailuresAreKeptWithTheStoryOnThisPhoneOnly() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PictureCheck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StoryStore(root: folder.appendingPathComponent("Stories"))
        let story = store.createStory(title: "The Lantern Road", bible: "# Bible")
        XCTAssertEqual(store.failedSheets(for: story), [])
        let list = [FailedSheet(key: "wren", look: "a small girl", style: "ink", picture: nil),
                    FailedSheet(key: "wren", layer: "fever", look: "pale", style: "ink", picture: "old.png")]
        store.saveFailedSheets(list, for: story)
        XCTAssertEqual(store.failedSheets(for: story), list)
        store.saveFailedSheets([], for: story)
        XCTAssertEqual(store.failedSheets(for: story), [])
        XCTAssertFalse(CloudRules.syncs("story/" + FailedSheet.fileName), "it's about this phone's painter")
    }
}
