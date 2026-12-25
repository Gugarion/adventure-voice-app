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

    private func read(_ p: [UInt8]) -> PictureCheckRules.Backdrop { PictureCheckRules.backdrop(p, width: w, height: h) }
    private func share(_ p: [UInt8]) -> Double { read(p).edge }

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
        XCTAssertLessThan(hat, PictureCheckRules.Backdrop.limits.edge, "a hat that touches the top edge")
    }

    func testAPaintedSceneBehindTheFigureFails() {
        XCTAssertTrue(read(picture([(0..<300, 0..<60)], [90, 130, 180])).isUneven, "sky above, ground below")
        XCTAssertTrue(read(picture([(150..<300, 0..<200)], [60, 60, 70])).isUneven, "a dark panel behind one half")
    }

    func testWhereTheLineIsDrawn() {
        let ground: [UInt8] = [200, 200, 200]
        func half(_ v: UInt8) -> Double { share(picture([(0..<100, 0..<200)], [v, v, v], on: ground)) }
        XCTAssertEqual(half(164), 0, "a shade of 36 is still the same background")
        XCTAssertGreaterThan(half(163), 0, "one more isn't")
        typealias Found = PictureCheckRules.Backdrop
        XCTAssertFalse(Found.limits.isUneven, "a sheet right on every limit passes")
        XCTAssertFalse(Found(edge: 0.193, corner: 0.29, frame: 0.87).isUneven, "the least plain of the good sheets")
        XCTAssertTrue(Found(edge: 0.243).isUneven, "a painted forge")
        XCTAssertTrue(Found(corner: 0.67).isUneven, "a shore behind one figure")
        XCTAssertTrue(Found(frame: 1).isUneven, "a framed graveyard")
    }

    /// Waves or cobbles: dark with a light spot every so often, over part of the picture.
    private func detailed(_ across: Range<Int>, _ down: Range<Int>) -> [UInt8] {
        var p = picture([(across, down)])
        for y in down {
            for x in across where (x / 2 + y / 2) % 2 == 0 {
                for c in 0..<3 { p[(y * w + x) * 4 + c] = 150 }
            }
        }
        return p
    }

    func testSceneryLowBehindOneFigureFails() {
        for across in [0..<100, 200..<300] {
            let shore = read(detailed(across, 120..<200))
            XCTAssertLessThan(shore.edge, PictureCheckRules.Backdrop.limits.edge, "the edge alone would let it through")
            XCTAssertGreaterThan(shore.corner, 0.9)
            XCTAssertTrue(shore.isUneven)
        }
    }

    func testAShadowOrACloakInTheCornerPasses() {
        XCTAssertEqual(read(picture([(0..<100, 176..<200)])).corner, 0, "off, but nothing to see in it")
        XCTAssertEqual(read(detailed(0..<20, 100..<170)).corner, 0, "a wing's tip that ends above the corner")
        XCTAssertEqual(read(detailed(0..<24, 180..<200)).corner, 0, "a boot or a tail at the very bottom")
        XCTAssertFalse(read(detailed(12..<100, 176..<200)).isUneven, "a train on the floor beside the corner")
    }

    func testAFramedPictureBehindOneFigureFails() {
        XCTAssertEqual(read(picture([(20..<100, 40..<160)])).frame, 1)
        XCTAssertEqual(read(picture([(0..<100, 40..<160)])).frame, 1, "at the left edge of the sheet")
        XCTAssertEqual(read(picture([(200..<300, 90..<200)])).frame, 1, "in the right corner")
        XCTAssertTrue(read(detailed(110..<190, 40..<160)).isUneven, "in the middle, clear of every edge")
    }

    func testAFigureIsNoFrame() {
        XCTAssertLessThan(read(picture([(140..<160, 20..<190)])).frame, 0.5, "a coat's straight sides: too narrow")
        XCTAssertLessThan(read(picture([(100..<200, 80..<100)])).frame, 0.5, "arms held out, or a crossbow: too low")
        let steps = (0..<20).map { ((100 - $0 * 3)..<(140 + $0 * 3), (40 + $0 * 7)..<(47 + $0 * 7)) }
        XCTAssertLessThan(read(picture(steps)).frame, 0.5, "a skirt that widens")
    }

    func testAPictureTooSmallToReadPasses() {
        XCTAssertEqual(PictureCheckRules.backdrop([], width: 300, height: 200), .init())
        XCTAssertEqual(PictureCheckRules.backdrop([UInt8](repeating: 9, count: 100 * 50 * 4), width: 100, height: 50), .init())
    }

    // MARK: What happens to a sheet that fails

    func testAFailedPictureIsPaintedAgainTwice() {
        func after(_ done: Int, writing: Bool = false, uneven: Bool = false, plate: Bool = false,
                   person: Bool = true) -> PictureCheckRules.Outcome {
            PictureCheckRules.outcome(writing: writing, uneven: uneven, done: done, plate: plate, person: person && !plate)
        }
        for done in 0...2 { XCTAssertEqual(after(done), .keep, "nothing wrong with it") }
        for done in 0...1 {
            XCTAssertEqual(after(done, writing: true), .repaint)
            XCTAssertEqual(after(done, uneven: true), .edit)
            XCTAssertEqual(after(done, writing: true, uneven: true), .edit)
            XCTAssertEqual(after(done, uneven: true, plate: true), .repaint, "an edit can change a creature's body")
            XCTAssertEqual(after(done, uneven: true, person: false), .repaint, "whichever way its sheet was asked for")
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
            PictureCheckRules.outcome(writing: writing, uneven: uneven, done: done, plate: false, person: true, mended: true)
        }
        XCTAssertEqual(after(1), .keep)
        XCTAssertEqual(after(1, writing: true), .keep)
        XCTAssertEqual(after(1, uneven: true), .edit, "edited once more")
        XCTAssertEqual(after(2, uneven: true), .giveUp)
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
