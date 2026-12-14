import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// PC scenes get each person's front view cut from their sheet (picture-foundation step 3d): the cut follows the
/// figure on the grey, keeps parts that stand apart from it, and gives up on pictures that aren't sheets.
final class SheetCropRulesTests: XCTestCase {
    private struct Canvas {
        let width: Int, height: Int
        var rgba: [UInt8]
        init(width: Int = 1280, height: Int = 832, grey: UInt8 = 128) {
            self.width = width; self.height = height
            rgba = [UInt8](repeating: grey, count: width * height * 4)
        }
        mutating func fill(x: Int, y: Int, w: Int, h: Int, colour: (UInt8, UInt8, UInt8) = (60, 30, 20)) {
            for yy in y..<min(height, y + h) { for xx in x..<min(width, x + w) {
                let i = (yy * width + xx) * 4
                rgba[i] = colour.0; rgba[i + 1] = colour.1; rgba[i + 2] = colour.2
            } }
        }
    }

    /// Three figures side by side, as every sheet is laid out.
    private func sheet() -> Canvas {
        var c = Canvas()
        for x in [140, 560, 980] { c.fill(x: x, y: 100, w: 160, h: 640) }
        return c
    }

    func testTheFrontViewIsTheLeftFigureWithAMargin() throws {
        let c = sheet()
        let box = try XCTUnwrap(SheetCropRules.frontView(rgba: c.rgba, width: c.width, height: c.height))
        XCTAssertLessThanOrEqual(box.x, 140 - 20)
        XCTAssertGreaterThanOrEqual(box.x + box.width, 300 + 20)
        XCTAssertLessThan(box.x + box.width, 560)               // the side view stays out
        XCTAssertLessThanOrEqual(box.y, 100 - 20)
        XCTAssertGreaterThanOrEqual(box.y + box.height, 740 + 20)
    }

    func testAPartStandingApartFromTheFigureIsKept() throws {
        var c = sheet()
        c.fill(x: 340, y: 120, w: 40, h: 60)                    // a wingtip past a gap, still in the left third
        let box = try XCTUnwrap(SheetCropRules.frontView(rgba: c.rgba, width: c.width, height: c.height))
        XCTAssertGreaterThanOrEqual(box.x + box.width, 380)
        XCTAssertLessThan(box.x + box.width, 560)
    }

    func testAWingCrossingTheThirdIsNotClipped() throws {
        var c = sheet()
        c.fill(x: 300, y: 300, w: 160, h: 30)                   // reaches past the third (426) but not the side view
        let box = try XCTUnwrap(SheetCropRules.frontView(rgba: c.rgba, width: c.width, height: c.height))
        XCTAssertGreaterThanOrEqual(box.x + box.width, 460)
    }

    func testTouchingViewsKeepOnlyTheLeftThird() throws {
        var c = sheet()
        c.fill(x: 300, y: 380, w: 700, h: 20)                   // a long tail joins all three views
        let box = try XCTUnwrap(SheetCropRules.frontView(rgba: c.rgba, width: c.width, height: c.height))
        XCTAssertLessThanOrEqual(box.x + box.width, 1280 / 3 + 24 + 8)
        XCTAssertGreaterThanOrEqual(box.height, 640)
    }

    func testAPictureThatIsNotASheetIsSentWhole() {
        var scene = Canvas()
        for y in stride(from: 0, to: 832, by: 8) {               // a painted scene: no flat grey anywhere
            scene.fill(x: 0, y: y, w: 1280, h: 4, colour: (UInt8(y % 200), 90, UInt8(255 - y % 200)))
        }
        XCTAssertNil(SheetCropRules.frontView(rgba: scene.rgba, width: scene.width, height: scene.height))
        let empty = Canvas()
        XCTAssertNil(SheetCropRules.frontView(rgba: empty.rgba, width: empty.width, height: empty.height))
        var tiny = Canvas()
        tiny.fill(x: 100, y: 100, w: 50, h: 50)                  // a small mark, not a figure
        XCTAssertNil(SheetCropRules.frontView(rgba: tiny.rgba, width: tiny.width, height: tiny.height))
    }
}
