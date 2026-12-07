#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class SheetBackgroundTests: XCTestCase {
    /// A w x h picture of `bg` with a `figure`-coloured block in the middle, as RGBA bytes.
    private func picture(w: Int, h: Int, bg: [UInt8], figure: [UInt8]) -> [UInt8] {
        var p = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let inBlock = x >= w / 3 && x < 2 * w / 3 && y >= h / 4 && y < 3 * h / 4
                let c = inBlock ? figure : bg
                for k in 0..<3 { p[(y * w + x) * 4 + k] = c[k] }
            }
        }
        return p
    }

    private func pixel(_ p: [UInt8], _ x: Int, _ y: Int, w: Int) -> [UInt8] { Array(p[(y * w + x) * 4..<(y * w + x) * 4 + 3]) }

    func testAPlainGreyBackgroundBecomesTheOneGrey() {
        let w = 60, h = 40
        for bg: [UInt8] in [[108, 109, 110], [183, 183, 183], [140, 141, 143]] {
            var p = picture(w: w, h: h, bg: bg, figure: [150, 40, 30])
            XCTAssertTrue(SheetBackground.snap(&p, width: w, height: h))
            XCTAssertEqual(pixel(p, 0, 0, w: w), [128, 128, 128])
            XCTAssertEqual(pixel(p, 5, h / 2, w: w), [128, 128, 128])
            XCTAssertEqual(pixel(p, w / 2, h / 2, w: w), [150, 40, 30], "the figure is untouched")
        }
    }

    func testASoftEdgeSwapsItsOldGreyForTheNewOne() {
        let w = 60, h = 40
        var p = picture(w: w, h: h, bg: [180, 180, 180], figure: [20, 20, 20])
        // One pixel just outside the block, half figure and half old grey.
        let x = w / 3 - 1, y = h / 2
        for k in 0..<3 { p[(y * w + x) * 4 + k] = 100 }
        XCTAssertTrue(SheetBackground.snap(&p, width: w, height: h))
        let edge = pixel(p, x, y, w: w)
        XCTAssertTrue(edge.allSatisfy { abs(Int($0) - 74) <= 3 }, "half of 20 and half of 128, not of 180: \(edge)")
    }

    func testAPictureWithoutAPlainEdgeIsLeftAlone() {
        let w = 60, h = 40
        var stripes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) { for k in 0..<3 { stripes[i * 4 + k] = UInt8((i % w) * 4 % 256) } }
        let before = stripes
        XCTAssertFalse(SheetBackground.snap(&stripes, width: w, height: h))
        XCTAssertEqual(stripes, before)
        var green = picture(w: w, h: h, bg: [60, 160, 70], figure: [150, 40, 30])
        XCTAssertFalse(SheetBackground.snap(&green, width: w, height: h), "a coloured background isn't a grey one")
    }

    func testAPictureComesBackTheSameSize() {
        let w = 48, h = 32
        let bytes = picture(w: w, h: h, bg: [170, 170, 170], figure: [10, 90, 200])
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        bytes.withUnsafeBufferPointer { _ = memcpy(ctx.data!, $0.baseAddress!, bytes.count) }
        let snapped = SheetBackground.snapped(ctx.makeImage()!)
        XCTAssertEqual(snapped.width, w)
        XCTAssertEqual(snapped.height, h)
    }
}
#endif
