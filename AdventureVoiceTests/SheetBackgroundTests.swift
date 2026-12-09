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
        for i in 0..<(w * h) { for k in 0..<3 { stripes[i * 4 + k] = (i % w + i / w) % 2 == 0 ? 30 : 220 } }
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

    /// A grey dress in front of a soft glow, on a background that darkens toward the bottom (build 49 left a
    /// ragged lighter cloud where the glow was).
    func testAGlowAndAGradientBecomeTheOneGreyAndAGreyDressStays() {
        let w = 120, h = 80
        var p = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let inDress = x >= 45 && x < 75 && y >= 15 && y < 70
                let dx = Double(x - 60), dy = Double(y - 40)
                let glow = max(0, 1 - (dx * dx + dy * dy).squareRoot() / 40) * 20
                let back = 140 - Double(y) * 0.4 + glow
                let value = inDress ? 92 : UInt8(back.rounded())
                for k in 0..<3 { p[(y * w + x) * 4 + k] = value }
            }
        }
        XCTAssertTrue(SheetBackground.snap(&p, width: w, height: h))
        for (x, y) in [(0, 0), (119, 79), (40, 40), (78, 30), (60, 10), (60, 75)] {
            XCTAssertEqual(pixel(p, x, y, w: w), [128, 128, 128], "(\(x), \(y))")
        }
        XCTAssertEqual(pixel(p, 60, 40, w: w), [92, 92, 92], "the grey dress is untouched")
    }

    func testBackgroundClosedInByTheFigureBecomesTheOneGreyButGreyClothStays() {
        // A red figure with three closed holes: the background seen through a gap, a grey cloth with a weave,
        // and a darker flat grey.
        let w = 120, h = 80
        var p = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                var c: [UInt8] = [150, 150, 151]
                if x >= 20 && x < 100 && y >= 15 && y < 65 {
                    c = [150, 40, 30]
                    if y >= 25 && y < 55 {
                        if x >= 28 && x < 44 { c = [150, 150, 151] }                        // the gap
                        if x >= 52 && x < 68 { let v: UInt8 = (x + y) % 2 == 0 ? 143 : 157; c = [v, v, v] }   // cloth
                        if x >= 76 && x < 92 { c = [120, 120, 120] }                        // a darker grey
                    }
                }
                for k in 0..<3 { p[(y * w + x) * 4 + k] = c[k] }
            }
        }
        XCTAssertTrue(SheetBackground.snap(&p, width: w, height: h))
        XCTAssertEqual(pixel(p, 0, 0, w: w), [128, 128, 128])
        XCTAssertEqual(pixel(p, 36, 40, w: w), [128, 128, 128], "the gap matches the background")
        XCTAssertTrue([[143, 143, 143], [157, 157, 157]].contains(pixel(p, 60, 40, w: w)), "the cloth is untouched")
        XCTAssertEqual(pixel(p, 84, 40, w: w), [120, 120, 120], "a different grey is untouched")
        XCTAssertEqual(pixel(p, 24, 20, w: w), [150, 40, 30], "the figure is untouched")
    }
}
#endif
