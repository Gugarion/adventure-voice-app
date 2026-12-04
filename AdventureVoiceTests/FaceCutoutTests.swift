import CoreGraphics
import Foundation
import ImageIO
import XCTest

/// Reaction faces come out round and transparent, with the face the same size and in the same place in every
/// one, whatever size the face was painted at.
final class FaceCutoutTests: XCTestCase {
    func testTheFaceAlwaysFillsTheSameShareOfTheCircle() {
        for face in [CGRect(x: 200, y: 100, width: 100, height: 120), CGRect(x: 40, y: 300, width: 260, height: 240),
                     CGRect(x: 0, y: 0, width: 30, height: 30)] {
            let c = FaceCutout.crop(face: face)
            XCTAssertEqual(c.width, c.height)
            XCTAssertEqual((face.width + face.height) / 2 / c.width, FaceCutout.faceShare, accuracy: 0.0001)
            XCTAssertEqual(c.midX, face.midX, accuracy: 0.0001)
            XCTAssertEqual((face.midY - c.minY) / c.height, FaceCutout.faceCentreY, accuracy: 0.0001)
        }
    }

    func testVisionsBoxBecomesPixelsFromTheTop() {
        // Vision counts from the bottom: a box in the top quarter of a 512 x 512 picture.
        let box = FaceCutout.pixelBox(CGRect(x: 0.25, y: 0.75, width: 0.5, height: 0.25), width: 512, height: 512)
        XCTAssertEqual(box, CGRect(x: 128, y: 0, width: 256, height: 128))
    }

    func testWithoutAFaceTheTopMiddleIsUsed() {
        let c = FaceCutout.fallbackCrop(width: 512, height: 512)
        XCTAssertEqual(c.width, c.height)
        XCTAssertEqual(c.midX, 256, accuracy: 0.0001)
        XCTAssertLessThan(c.minY, 512 * 0.1)
    }

    func testTheResultIsRoundTransparentAndAlwaysTheSameSize() throws {
        let painted = try XCTUnwrap(Self.solid(width: 512, height: 512))
        let out = try XCTUnwrap(FaceCutout.compose(painted, mask: nil, crop: CGRect(x: 0, y: 0, width: 512, height: 512)))
        XCTAssertEqual(out.width, FaceCutout.side)
        XCTAssertEqual(out.height, FaceCutout.side)
        let px = try XCTUnwrap(Self.pixels(out))
        let s = FaceCutout.side
        for (x, y) in [(1, 1), (s - 2, 1), (1, s - 2), (s - 2, s - 2)] { XCTAssertEqual(px.alpha(x, y), 0, "corner \(x),\(y)") }
        XCTAssertEqual(px.alpha(s / 2, s / 2), 255)
        XCTAssertEqual(px.alpha(s / 2, 3), 255)          // the circle reaches the edges
    }

    func testTheBackgroundIsCutAwayThroughTheMask() throws {
        let painted = try XCTUnwrap(Self.solid(width: 512, height: 512))
        // Keep only the right half.
        let mask = try XCTUnwrap(Self.halfMask(width: 512, height: 512))
        let out = try XCTUnwrap(FaceCutout.compose(painted, mask: mask, crop: CGRect(x: 0, y: 0, width: 512, height: 512)))
        let px = try XCTUnwrap(Self.pixels(out))
        let s = FaceCutout.side
        XCTAssertEqual(px.alpha(s / 4, s / 2), 0)
        XCTAssertEqual(px.alpha(3 * s / 4, s / 2), 255)
    }

    func testACropPastThePicturesEdgeStaysTransparentThere() throws {
        let painted = try XCTUnwrap(Self.solid(width: 512, height: 512))
        // The face sits high, so the square reaches above the picture: its top stays empty.
        let out = try XCTUnwrap(FaceCutout.compose(painted, mask: nil, crop: CGRect(x: 0, y: -256, width: 512, height: 512)))
        let px = try XCTUnwrap(Self.pixels(out))
        let s = FaceCutout.side
        XCTAssertEqual(px.alpha(s / 2, s / 4), 0)
        XCTAssertEqual(px.alpha(s / 2, 3 * s / 4), 255)
    }

    /// Painted faces in AdventureVoiceTests/Fixtures/faces (made-up characters, painted with the same model and
    /// prompt as the app) go through the real cut-out. The results and a contact sheet of all of them are written
    /// to FACE_SHOTS_DIR (or a temporary folder) for a person to look at.
    func testPaintedFacesComeOutAlike() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let dir = here.appendingPathComponent("Fixtures/faces")
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try XCTSkipIf(files.isEmpty, "no painted sample faces")
        let outDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FACE_SHOTS_DIR"]
                         ?? NSTemporaryDirectory() + "face-shots")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        var outs: [CGImage] = []
        for f in files {
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(f as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            let out = try XCTUnwrap(FaceCutout.make(src), f.lastPathComponent)
            XCTAssertEqual(out.width, FaceCutout.side)
            XCTAssertEqual(out.height, FaceCutout.side)
            let px = try XCTUnwrap(Self.pixels(out))
            XCTAssertEqual(px.alpha(1, 1), 0, "\(f.lastPathComponent): corner not transparent")
            // Found again in the result, the face is the size and place the rules set.
            if FaceCutout.largestFace(in: src) != nil, let again = FaceCutout.largestFace(in: out) {
                XCTAssertEqual((again.width + again.height) / 2, FaceCutout.faceShare, accuracy: 0.12, f.lastPathComponent)
                XCTAssertEqual(again.midX, 0.5, accuracy: 0.08, f.lastPathComponent)
            }
            try Self.write(out, to: outDir.appendingPathComponent(f.deletingPathExtension().lastPathComponent + "-round.png"))
            outs.append(out)
        }
        if let sheet = Self.contactSheet(outs) { try Self.write(sheet, to: outDir.appendingPathComponent("contact-sheet.png")) }
        print("Round faces written to \(outDir.path)")
    }

    // MARK: Helpers

    struct Pixels {
        let data: [UInt8], width: Int
        func alpha(_ x: Int, _ y: Int) -> UInt8 { data[(y * width + x) * 4 + 3] }
    }

    static func pixels(_ image: CGImage) -> Pixels? {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Pixels(data: data, width: w) : nil      // row 0 is the top
    }

    static func solid(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    static func halfMask(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        return ctx.makeImage()
    }

    /// All the faces side by side on a checkerboard, so any leftover background shows.
    static func contactSheet(_ faces: [CGImage]) -> CGImage? {
        guard !faces.isEmpty else { return nil }
        let s = FaceCutout.side, cols = min(4, faces.count), rows = (faces.count + cols - 1) / cols
        guard let ctx = CGContext(data: nil, width: cols * s, height: rows * s, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let tile = 16
        for y in stride(from: 0, to: rows * s, by: tile) {
            for x in stride(from: 0, to: cols * s, by: tile) {
                let light = ((x / tile) + (y / tile)) % 2 == 0
                ctx.setFillColor(gray: light ? 0.92 : 0.75, alpha: 1)
                ctx.fill(CGRect(x: x, y: y, width: tile, height: tile))
            }
        }
        for (i, face) in faces.enumerated() {
            let col = i % cols, row = i / cols
            ctx.draw(face, in: CGRect(x: col * s, y: (rows - 1 - row) * s, width: s, height: s))
        }
        return ctx.makeImage()
    }

    static func write(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
