import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Stop while the story is read never ends the app: a mic with no format isn't opened.
final class MicRulesTests: XCTestCase {
    func testAMicWithNoFormatIsNotOpened() {
        XCTAssertFalse(MicRules.isUsable(sampleRate: 0, channels: 0))
        XCTAssertFalse(MicRules.isUsable(sampleRate: 0, channels: 1))
        XCTAssertFalse(MicRules.isUsable(sampleRate: 48_000, channels: 0))
        XCTAssertFalse(MicRules.isUsable(sampleRate: .nan, channels: 1))
    }

    func testARealMicIsOpened() {
        XCTAssertTrue(MicRules.isUsable(sampleRate: 48_000, channels: 1))
        XCTAssertTrue(MicRules.isUsable(sampleRate: 16_000, channels: 2))
    }
}
