import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class LibraryRulesTests: XCTestCase {
    func testSecondLine() {
        XCTAssertEqual(LibraryRules.chapterLine(3, complete: false), "Chapter 3")
        XCTAssertEqual(LibraryRules.chapterLine(3, complete: true), "Chapter 3 complete")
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
