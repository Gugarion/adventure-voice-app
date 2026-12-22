import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Pictures are decoded no bigger than they're shown.
final class PictureSizeRulesTests: XCTestCase {
    private let wide = PictureSize(width: 1344, height: 768)

    private func size(_ width: Double, _ height: Double, scale: Double = 3, fill: Bool = false) -> PictureSize? {
        PictureSizeRules.decodeSize(file: wide, width: width, height: height, scale: scale, fill: fill)
    }

    func testFitShowsTheWholePictureInTheBox() {
        XCTAssertEqual(size(224, 224), PictureSize(width: 672, height: 384))       // width decides
        XCTAssertEqual(size(1000, 128), PictureSize(width: 672, height: 384))      // height decides
    }

    func testFillCoversTheBox() {
        XCTAssertEqual(size(64, 64, fill: true), PictureSize(width: 336, height: 192))
    }

    func testNeverAboveTheFile() {
        XCTAssertEqual(size(1000, 1000), wide)
        XCTAssertEqual(size(100, 300, fill: true), wide)
    }

    func testPartPixelsRoundUp() {
        XCTAssertEqual(size(100, 100, scale: 1), PictureSize(width: 100, height: 58))
    }

    func testNoBoxNothingToDecode() {
        XCTAssertNil(size(0, 100))
        XCTAssertNil(size(100, 0))
        XCTAssertNil(PictureSizeRules.decodeSize(file: PictureSize(width: 0, height: 0), width: 10, height: 10,
                                                 scale: 2, fill: false))
    }

    func testAPictureStoredOnItsSideHasItsShapeTurned() {
        for orientation in 1...4 { XCTAssertEqual(PictureSizeRules.upright(wide, orientation: orientation), wide) }
        for orientation in 5...8 {
            XCTAssertEqual(PictureSizeRules.upright(wide, orientation: orientation), PictureSize(width: 768, height: 1344))
        }
    }

    func testCostAndLimit() {
        XCTAssertEqual(PictureSizeRules.cost(wide), 4_128_768)
        XCTAssertEqual(PictureSizeRules.cacheLimit, 33_554_432)
    }
}
