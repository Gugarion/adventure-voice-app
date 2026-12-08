import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class LibraryRulesTests: XCTestCase {
    func testSecondLine() {
        XCTAssertEqual(SessionZero.label(chapter: 3, complete: false, setup: false), "Chapter 3")
        XCTAssertEqual(SessionZero.label(chapter: 3, complete: true, setup: false), "Chapter 3 complete")
        XCTAssertEqual(SessionZero.label(chapter: 1, complete: false, setup: true), "Session zero")
        XCTAssertNil(LibraryRules.tableLine(friends: 0, movesWaiting: 0))
        XCTAssertEqual(LibraryRules.tableLine(friends: 1, movesWaiting: 0), "1 friend")
        XCTAssertEqual(LibraryRules.tableLine(friends: 3, movesWaiting: 0), "3 friends")
        XCTAssertEqual(LibraryRules.tableLine(friends: 3, movesWaiting: 2), "2 moves waiting")
    }

    func testNames() {
        XCTAssertNil(LibraryRules.cleanName("   "))
        XCTAssertEqual(LibraryRules.cleanName("  The Long Road "), "The Long Road")
        XCTAssertEqual(LibraryRules.cleanName(String(repeating: "a", count: 200))?.count, 80)
    }
}
