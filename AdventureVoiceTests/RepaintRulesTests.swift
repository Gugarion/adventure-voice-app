import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A scene painted again: one picture in use, at most one new painting beside it, nothing else kept.
final class RepaintRulesTests: XCTestCase {
    private func pic(_ file: String, chapter: Int = 1, turn: Int = 0, chosen: Bool = false, draft: Bool? = nil) -> Illustration {
        var p = Illustration(chapter: chapter, turn: turn, scene: "s", cast: [], place: nil, file: file, backend: "PC", chosen: chosen)
        p.draft = draft
        return p
    }

    func testTheChosenPictureIsInUseElseTheNewestThatIsntADraft() {
        XCTAssertEqual(RepaintRules.current([pic("a"), pic("b", chosen: true), pic("c")])?.file, "b")
        XCTAssertEqual(RepaintRules.current([pic("a"), pic("b"), pic("c", draft: true)])?.file, "b")
        XCTAssertNil(RepaintRules.draft([pic("a", chosen: true)]))
        XCTAssertEqual(RepaintRules.draft([pic("a", chosen: true), pic("b", draft: true)])?.file, "b")
    }

    func testTidyKeepsThePictureInUseAndOneDraftPerTurn() {
        let all = [pic("a"), pic("b", chosen: true), pic("c"), pic("d", draft: true), pic("e", draft: true),
                   pic("f", turn: 1), pic("g", turn: 1), pic("h", chapter: 2)]
        let (keep, drop) = RepaintRules.tidy(all)
        XCTAssertEqual(keep.map(\.file), ["b", "e", "g", "h"])
        XCTAssertEqual(drop.map(\.file), ["a", "c", "d", "f"])
        XCTAssertEqual(keep.filter(\.chosen).map(\.file), ["b", "g", "h"])
        XCTAssertFalse(RepaintRules.needsTidy(keep))
        XCTAssertTrue(RepaintRules.needsTidy(all))
    }

    func testALoneDraftBecomesThePicture() {
        let (keep, _) = RepaintRules.tidy([pic("a", draft: true)])
        XCTAssertEqual(keep.map(\.file), ["a"])
        XCTAssertTrue(keep[0].chosen)
        XCTAssertNil(keep[0].draft)
    }

    func testTheFirstPictureIsUsedAndARepaintWaitsBesideIt() {
        let first = RepaintRules.arrive(pic("a"), redraw: false, in: [])
        XCTAssertTrue(first.list[0].chosen)
        let again = RepaintRules.arrive(pic("b"), redraw: false, in: first.list + [pic("x", turn: 3, chosen: true)])
        XCTAssertEqual(again.list.map(\.file), ["a", "x", "b"])
        XCTAssertEqual(again.list.last?.draft, true)
        XCTAssertTrue(again.drop.isEmpty)
        let third = RepaintRules.arrive(pic("c"), redraw: false, in: again.list)
        XCTAssertEqual(third.drop.map(\.file), ["b"])
        XCTAssertEqual(third.list.map(\.file), ["a", "x", "c"])
    }

    func testKeepingOneDropsTheOther() {
        let list = [pic("a", chosen: true), pic("b", draft: true)]
        let new = RepaintRules.keep(new: true, chapter: 1, turn: 0, in: list)
        XCTAssertEqual(new.list.map(\.file), ["b"])
        XCTAssertEqual(new.drop.map(\.file), ["a"])
        XCTAssertTrue(new.list[0].chosen)
        let old = RepaintRules.keep(new: false, chapter: 1, turn: 0, in: list)
        XCTAssertEqual(old.list.map(\.file), ["a"])
        XCTAssertEqual(old.drop.map(\.file), ["b"])
        XCTAssertEqual(RepaintRules.keep(new: true, chapter: 1, turn: 0, in: [pic("a", chosen: true)]).list.map(\.file), ["a"])
    }

    func testAFileStillUsedIsNotDeleted() {
        let drop = [pic("a"), pic("b"), pic("c")]
        XCTAssertEqual(RepaintRules.deletable(drop, keeping: [pic("b", turn: 2)], inUse: ["c"]), ["a"])
    }

    func testSteppingBackKeepsTheTurnsPictureWhenItsSavedOneIsGone() {
        let saved = [pic("old", chosen: true), pic("t1", turn: 1, chosen: true)]
        let now = [pic("kept", chosen: true), pic("t1", turn: 1, chosen: true), pic("t2", turn: 2, chosen: true)]
        let files: Set<String> = ["kept", "t1", "t2"]
        let out = RepaintRules.restore(saved: saved, current: now) { files.contains($0) }
        XCTAssertEqual(Set(out.map(\.file)), ["t1", "kept"])
    }
}
