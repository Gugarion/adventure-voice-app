import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Status notices that open what they talk about: a finished picture opens its scene, sheet or world card.
final class NoticeLinkTests: XCTestCase {
    func testPictureOpensWhatItWasPaintedFor() {
        XCTAssertEqual(PictureNotice.link(world: "harbour", key: nil, chapter: 2, turn: 4), .world("harbour"))
        XCTAssertEqual(PictureNotice.link(world: nil, key: "mira", chapter: nil, turn: nil), .look("mira"))
        XCTAssertEqual(PictureNotice.link(world: nil, key: nil, chapter: 2, turn: 4), .scene(chapter: 2, turn: 4))
        XCTAssertNil(PictureNotice.link(world: nil, key: nil, chapter: 2, turn: nil))
    }

    func testLateWordsSayWhatTheSheetIs() {
        XCTAssertEqual(PictureNotice.lateFromPC(.look("mira"), name: "Mira"), "Mira's reference sheet from your PC is ready.")
        XCTAssertEqual(PictureNotice.lateFromPC(.look("mira"), name: ""), "A reference sheet from your PC is ready.")
        XCTAssertEqual(PictureNotice.lateFromPC(.world("harbour"), name: "the harbour"), "The picture of the harbour from your PC is ready.")
        XCTAssertEqual(PictureNotice.lateFromPC(.scene(chapter: 1, turn: 3), name: nil), "A picture your PC finished is in the story now.")
    }

    func testALaterPlainNoticeDoesNotOpenTheOldLink() {
        let linked = LinkedNotice(text: "A new painting is ready.", link: .scene(chapter: 1, turn: 2))
        XCTAssertEqual(linked.opens(shown: "A new painting is ready."), .scene(chapter: 1, turn: 2))
        XCTAssertNil(linked.opens(shown: "Revised."))
        XCTAssertNil(linked.opens(shown: nil))
    }

    func testLinkedNoticeStaysLongEnoughToTap() {
        XCTAssertEqual(PictureNotice.seconds(linked: false, voiceOver: false), 8)
        XCTAssertEqual(PictureNotice.seconds(linked: true, voiceOver: false), 20)
        XCTAssertEqual(PictureNotice.seconds(linked: false, voiceOver: true), 20)
    }
}
